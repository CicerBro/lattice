import AppKit

// The disposable call fixture publishes synthetic frames. This receiver
// never requests microphone or camera access and cannot publish a track.
func checkLiveKit() async {
    guard let token = ProcessInfo.processInfo.environment["LATTICE_TEST_TOKEN"],
          ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil,
          CommandLine.arguments.contains("--call-benchmark"),
          let content = NSApp.windows.first(where: { $0.canBecomeMain })?.contentView
    else { print("FAIL call fixture setup"); exit(74) }
    let media = CallMedia()
    try? await Task.sleep(for: .seconds(3))
    guard NSClassFromString("LatticeLiveKitEngine") == nil else { print("FAIL early media load"); exit(74) }
    let idle = footprint()
    do {
        try await media.connectToFixture(token: token)
        for _ in 0..<100 {
            if media.participants.contains(where: { $0.id == "fixture" && $0.camera }) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let engine = media.engine, media.participants.contains(where: { $0.id == "fixture" && $0.camera })
        else { throw CallMediaError.connection }
        guard engine.subscribedVideoCount == 0 else { throw CallMediaError.connection }
        let video = engine.attachVideo("fixture")
        video.frame = NSRect(x: 24, y: 24, width: 640, height: 360)
        content.addSubview(video)
        for _ in 0..<150 {
            if engine.isRendering(video) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard engine.isRendering(video) else { throw CallMediaError.connection }
        try await Task.sleep(for: .seconds(3))
        guard engine.isRendering(video) else { throw CallMediaError.connection }
        guard engine.subscribedVideoCount == 1 else { throw CallMediaError.connection }
        let active = footprint()
        engine.detachVideo(video)
        video.removeFromSuperview()
        for _ in 0..<20 where engine.subscribedVideoCount != 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard engine.subscribedVideoCount == 0 else { throw CallMediaError.connection }
        print("PASS remote video subscriptions 0 → 1 → 0 as tile appears and disappears")
        await media.disconnect()
        guard media.engine == nil, media.participants.isEmpty else { throw CallMediaError.connection }
        print("PASS lazy engine load and receive-only synthetic video, idle MiB", idle, "active MiB", active)
    } catch {
        await media.disconnect()
        print("FAIL local LiveKit benchmark", type(of: error))
        exit(74)
    }
    try? await Task.sleep(for: .seconds(4))
    print("After disconnect MiB", footprint())
}
