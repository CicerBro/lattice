import Foundation
import LatticeKit

/// One session per signed-in account. Merely selecting a room must not load a media engine.
@Observable final class VoiceSession {
    enum Phase: String {
        case idle = "Disconnected", joining = "Joining…", connected = "Voice connected", leaving = "Leaving…"
    }

    private(set) var phase: Phase = .idle
    private(set) var room: Channel?
    private(set) var microphone = false
    private(set) var camera = false
    private(set) var changing = false
    private(set) var media: CallMedia?
    private(set) var message: String?
    private(set) var preview = false
    private var messageRoom: String?
    @ObservationIgnored private var rtc: RTCSession?
    @ObservationIgnored private var joining: Task<Void, Never>?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var control: Task<Void, Never>?
    @ObservationIgnored private var cleanup: Task<Void, Never>?

    func message(for channel: Channel) -> String? { messageRoom == channel.id ? message : nil }

    func join(_ channel: Channel, in chat: Chat, video: Bool) {
        guard phase == .idle, !chat.busy, chat.current?.isVoice == true, chat.selected == channel.id,
              chat.preview || (chat.account != nil && chat.active?.encrypted == false) else { return }
        room = channel
        messageRoom = channel.id
        message = nil
        preview = chat.preview
        if preview {
            microphone = true
            camera = video
            phase = .connected
            return
        }
        guard let account = chat.account else { return }
        phase = .joining
        joining = Task { [self] in
            defer { joining = nil }
            do {
                try Task.checkCancellation()
                let session = try await account.joinRTC(roomID: channel.id)
                guard !Task.isCancelled else {
                    await session.leave()
                    return
                }
                rtc = session
                let engine = CallMedia()
                media = engine
                engine.onDisconnected = { [weak self] in
                    self?.stop("The call disconnected. Join again when you’re ready.")
                }
                monitor = Task { [weak self] in
                    for await failure in session.failures {
                        guard !Task.isCancelled else { return }
                        self?.stop(failure.errorDescription ?? "The Matrix call ended.")
                        return
                    }
                }
                try await engine.connect(url: session.url, token: session.token, video: video)
                guard !Task.isCancelled else { return }
                microphone = true
                camera = video
                phase = .connected
            } catch {
                guard !Task.isCancelled else { return }
                // Never display raw transport errors as they may contain the access URL.
                stop((error as? RTCFailure)?.errorDescription ?? (error as? CallMediaError)?.errorDescription
                     ?? "Couldn’t join. Check your connection and try again.")
            }
        }
    }

    func toggleMicrophone() { change(camera: false) }
    func toggleCamera() { change(camera: true) }

    private func change(camera isCamera: Bool) {
        guard phase == .connected, !changing else { return }
        let enabled = isCamera ? !camera : !microphone
        if preview {
            if isCamera { camera = enabled } else { microphone = enabled }
            return
        }
        guard let media else { return }
        changing = true
        message = nil
        control = Task {
            defer {
                if !Task.isCancelled {
                    changing = false
                    control = nil
                }
            }
            do {
                if isCamera { try await media.setCamera(enabled) }
                else { try await media.setMicrophone(enabled) }
                guard !Task.isCancelled else { return }
                if isCamera { camera = enabled } else { microphone = enabled }
            } catch {
                guard !Task.isCancelled else { return }
                if !enabled {
                    stop("The call ended because the device couldn’t be switched off.")
                } else {
                    message = (error as? CallMediaError)?.errorDescription ?? "Couldn’t enable the device."
                }
            }
        }
    }

    func leave() async {
        stop(nil)
        await cleanup?.value
    }

    private func stop(_ reason: String?) {
        guard phase == .connected || phase == .joining else { return }
        phase = .leaving
        message = reason
        monitor?.cancel()
        monitor = nil
        joining?.cancel()
        control?.cancel()
        media?.onDisconnected = nil
        let engine = media, session = rtc, connect = joining, change = control
        media = nil
        rtc = nil
        control = nil
        microphone = false
        camera = false
        changing = false
        cleanup = Task {
            // Release local capture first, even if the homeserver is unreachable.
            await engine?.disconnect()
            await session?.leave()
            await connect?.value
            await change?.value
            preview = false
            room = nil
            phase = .idle
            cleanup = nil
        }
    }
}
