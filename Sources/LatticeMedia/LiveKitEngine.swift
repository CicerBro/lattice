import AppKit
import LiveKit
import MediaBridge

/// Created by name only on Join. Each instance owns a single call, including
/// the renderers attached by SwiftUI and their remote video subscriptions.
@MainActor @objc(LatticeLiveKitEngine)
public final class LiveKitEngine: NSObject, MediaEngine {
    public var onChange: (() -> Void)?
    public var onDisconnect: (() -> Void)?
    private var room: Room?
    private var views = [VideoView: String]()
    private var syncing: Task<Void, Never>?
    private var needsSync = false
    private var requestedVideo = Set<Track.Sid>()

    public override init() { super.init() }

    public func connect(url: String, token: String) async throws {
        // WebRTC's Apple H.264 implementation uses VideoToolbox where available.
        // Leave the codec set negotiable for peers that require another codec.
        let video = VideoPublishOptions(simulcast: true, preferredCodec: .h264)
        let options = RoomOptions(defaultVideoPublishOptions: video, adaptiveStream: true,
                                  dynacast: true, stopLocalTrackOnUnpublish: true)
        let current = Room(delegate: self, connectOptions: ConnectOptions(autoSubscribe: false), roomOptions: options)
        room = current
        try await current.connect(url: url, token: token)
        guard room === current, !Task.isCancelled else {
            await current.disconnect()
            throw CancellationError()
        }
        update()
    }

    public func disconnect() async {
        guard let current = room else { return }
        room = nil
        syncing?.cancel()
        syncing = nil
        for view in views.keys { view.track = nil }
        views.removeAll()
        requestedVideo.removeAll()
        // Stop capture before waiting for a network round trip to leave.
        for publication in current.localParticipant.trackPublications.values {
            try? await publication.track?.stop()
        }
        await current.disconnect()
    }

    public func microphone(_ enabled: Bool) async throws {
        guard let room else { throw CancellationError() }
        let publication = try await room.localParticipant.setMicrophone(enabled: enabled)
        try await finish(publication, in: room)
    }

    public func camera(_ enabled: Bool) async throws {
        guard let room else { throw CancellationError() }
        let publication = try await room.localParticipant.setCamera(enabled: enabled)
        try await finish(publication, in: room)
    }

    private func finish(_ publication: LocalTrackPublication?, in current: Room) async throws {
        guard room === current else {
            try? await publication?.track?.stop()
            throw CancellationError()
        }
        update()
    }

    private var peers: [Participant] {
        guard let room else { return [] }
        let remote = room.remoteParticipants.values.sorted { ($0.joinedAt ?? .distantPast) < ($1.joinedAt ?? .distantPast) }
        return [room.localParticipant] + remote
    }

    public func enumerate(_ visitor: (String, String, Bool, Bool, Bool, Bool) -> Void) {
        for peer in peers {
            guard let id = peer.identity?.stringValue else { continue }
            let name = peer.name.flatMap { $0.isEmpty ? nil : $0 } ?? id
            visitor(id, name, !peer.isMicrophoneEnabled(), video(of: peer) != nil,
                    peer.isSpeaking, peer is LocalParticipant)
        }
    }

    private func video(of peer: Participant) -> TrackPublication? {
        peer.videoTracks.first { !$0.isMuted && $0.source == .camera }
            ?? peer.videoTracks.first { !$0.isMuted }
    }

    public func attachVideo(_ identity: String) -> NSView {
        let view = VideoView()
        view.layoutMode = .fit
        views[view] = identity
        update()
        return view
    }

    public func detachVideo(_ view: NSView) {
        guard let video = view as? VideoView else { return }
        video.track = nil
        views.removeValue(forKey: video)
        update()
    }

    public var subscribedVideoCount: Int {
        guard let room else { return 0 }
        return room.remoteParticipants.values.reduce(0) { count, peer in
            count + peer.videoTracks.filter(\.isSubscribed).count
        }
    }

    public func isRendering(_ view: NSView) -> Bool { (view as? VideoView)?.isRendering == true }

    // Serialize subscription changes. A tile that scrolls offscreen during
    // subscribe must finish unsubscribed, even if the request was in flight.
    private func update() {
        guard let room else { return }
        onChange?()
        needsSync = true
        guard syncing == nil else { return }
        syncing = Task {
            defer { syncing = nil }
            while needsSync, self.room === room, !Task.isCancelled {
                needsSync = false
                var requested = Set<Track.Sid>()
                for peer in peers {
                    guard let id = peer.identity?.stringValue else { continue }
                    let visible = views.filter { $0.value == id }
                    let published = visible.isEmpty ? nil : video(of: peer)
                    for view in visible.keys { view.track = published?.track as? VideoTrack }
                    for case let track as RemoteTrackPublication in peer.trackPublications.values {
                        guard self.room === room, !Task.isCancelled else { return }
                        let wanted = track.kind == .audio || track === published
                        if wanted && track.kind == .video { requested.insert(track.sid) }
                        guard wanted || track.isSubscribed || requestedVideo.contains(track.sid) else { continue }
                        try? await track.set(subscribed: wanted)
                    }
                }
                requestedVideo = requested
            }
        }
    }
}

extension LiveKitEngine: RoomDelegate {
    private nonisolated func changed() {
        Task { @MainActor [weak self] in self?.update() }
    }

    public nonisolated func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        Task { @MainActor [weak self] in
            guard let self, self.room === room else { return }
            self.onDisconnect?()
        }
    }

    public nonisolated func roomDidReconnect(_ room: Room) { changed() }
    public nonisolated func room(_ room: Room, participantDidConnect participant: RemoteParticipant) { changed() }
    public nonisolated func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) { changed() }
    public nonisolated func room(_ room: Room, didUpdateSpeakingParticipants participants: [Participant]) {
        Task { @MainActor [weak self] in self?.onChange?() }
    }
    public nonisolated func room(_ room: Room, participant: Participant, didUpdateName name: String) { changed() }
    public nonisolated func room(_ room: Room, participant: RemoteParticipant, didPublishTrack publication: RemoteTrackPublication) { changed() }
    public nonisolated func room(_ room: Room, participant: RemoteParticipant, didUnpublishTrack publication: RemoteTrackPublication) { changed() }
    public nonisolated func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) { changed() }
    public nonisolated func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) { changed() }
    public nonisolated func room(_ room: Room, participant: Participant, trackPublication: TrackPublication, didUpdateIsMuted isMuted: Bool) { changed() }
}
