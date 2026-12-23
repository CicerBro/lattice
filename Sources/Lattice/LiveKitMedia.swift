import AVFoundation
import MediaBridge
import SwiftUI

struct CallParticipant: Identifiable, Equatable {
    let id, name: String
    let muted, camera, speaking, isLocal: Bool
}

enum CallMediaError: LocalizedError {
    case unavailable, connection, microphone, camera, permission(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "The call engine is missing. Reinstall Lattice to make calls."
        case .connection: "Couldn’t connect to the voice server. Check your connection and try again."
        case .microphone: "Couldn’t start the microphone. Check your audio input."
        case .camera: "Couldn’t start the camera. Check that the camera is available."
        case .permission(let device): "Allow \(device) access in System Settings → Privacy & Security."
        }
    }
}

@Observable final class CallMedia {
    private(set) var participants = [CallParticipant]()
    @ObservationIgnored var onDisconnected: (() -> Void)?
    @ObservationIgnored private(set) var engine: (any MediaEngine)?
    @ObservationIgnored private var receivesVideo = false

    // Never unload a library that registered Objective-C classes. Its room,
    // renderers and capture sessions have a separate, strictly per-call lifetime.
    private static let factory: (any MediaEngine.Type)? = {
        guard let path = Bundle.main.privateFrameworksURL?.appending(path: "libLatticeMedia.dylib").path,
              dlopen(path, RTLD_NOW | RTLD_LOCAL) != nil else { return nil }
        return NSClassFromString("LatticeLiveKitEngine") as? any MediaEngine.Type
    }()

    func connect(url: String, token: String, video: Bool) async throws {
        guard URL(string: url)?.scheme == "wss" else { throw CallMediaError.connection }
        try await start(url: url, token: token, video: video, capture: true)
    }

    private func start(url: String, token: String, video: Bool, capture: Bool) async throws {
        try Task.checkCancellation()
        guard engine == nil, let factory = Self.factory else { throw CallMediaError.unavailable }
        let current = factory.init()
        engine = current
        receivesVideo = video
        current.onChange = { [weak self] in self?.refresh() }
        current.onDisconnect = { [weak self, weak current] in
            guard let self, let current, self.engine === current else { return }
            self.onDisconnected?()
        }
        do {
            if capture {
                try await permission(.audio, current)
                if video { try await permission(.video, current) }
            }
            do { try await current.connect(url: url, token: token) }
            catch { throw CallMediaError.connection }
            try check(current)
            if capture {
                try await setMicrophone(true)
                if video { try await setCamera(true) }
            }
            refresh()
        } catch {
            if engine === current { await disconnect() }
            throw error
        }
    }

    func setMicrophone(_ enabled: Bool) async throws {
        guard let current = engine else { throw CancellationError() }
        if enabled { try await permission(.audio, current) }
        do { try await current.microphone(enabled) } catch { throw CallMediaError.microphone }
        try check(current)
        refresh()
    }

    func setCamera(_ enabled: Bool) async throws {
        guard let current = engine else { throw CancellationError() }
        if enabled { try await permission(.video, current) }
        do { try await current.camera(enabled) } catch { throw CallMediaError.camera }
        try check(current)
        receivesVideo = enabled
        refresh()
    }

    func disconnect() async {
        guard let current = engine else { return }
        engine = nil
        current.onChange = nil
        current.onDisconnect = nil
        participants.removeAll()
        receivesVideo = false
        await current.disconnect()
    }

    private func permission(_ type: AVMediaType, _ current: any MediaEngine) async throws {
        try check(current)
        if AVCaptureDevice.authorizationStatus(for: type) != .authorized,
           !(await AVCaptureDevice.requestAccess(for: type)) {
            throw CallMediaError.permission(type == .video ? "camera" : "microphone")
        }
        try check(current)
    }

    private func check(_ current: any MediaEngine) throws {
        guard engine === current else { throw CancellationError() }
        try Task.checkCancellation()
    }

    private func refresh() {
        var next = [CallParticipant]()
        engine?.enumerate { id, name, muted, camera, speaking, local in
            next.append(CallParticipant(id: id, name: name, muted: muted, camera: receivesVideo && camera,
                                        speaking: speaking, isLocal: local))
        }
        if participants != next { participants = next }
    }

    func connectToFixture(token: String) async throws {
        guard ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil,
              CommandLine.arguments.contains("--call-benchmark") else { throw CallMediaError.connection }
        try await start(url: "ws://127.0.0.1:17880", token: token, video: true, capture: false)
    }
}

struct VideoTile: View {
    let media: CallMedia
    let participant: CallParticipant

    var body: some View {
        if participant.camera, let engine = media.engine {
            VideoRenderer(engine: engine, identity: participant.id)
                .id(participant.id)
        }
    }
}

private struct VideoRenderer: NSViewRepresentable {
    let engine: any MediaEngine
    let identity: String

    func makeCoordinator() -> any MediaEngine { engine }
    func makeNSView(context: Context) -> NSView { engine.attachVideo(identity) }
    func updateNSView(_ view: NSView, context: Context) {}
    static func dismantleNSView(_ view: NSView, coordinator: any MediaEngine) { coordinator.detachVideo(view) }
}
