import AppKit

// The executable and the on-demand library share only this interface. Nothing
// importing LiveKit or WebRTC is linked into the chat process at launch.
@MainActor @objc(LatticeMediaEngine)
public protocol MediaEngine: AnyObject {
    init()
    var onChange: (() -> Void)? { get set }
    var onDisconnect: (() -> Void)? { get set }
    func connect(url: String, token: String) async throws
    func disconnect() async
    func microphone(_ enabled: Bool) async throws
    func camera(_ enabled: Bool) async throws
    func enumerate(_ visitor: (String, String, Bool, Bool, Bool, Bool) -> Void)
    func attachVideo(_ identity: String) -> NSView
    func detachVideo(_ view: NSView)
    var subscribedVideoCount: Int { get }
    func isRendering(_ view: NSView) -> Bool
}
