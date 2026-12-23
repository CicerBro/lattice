import AVKit
import LatticeKit

// Reusable rows create an AVPlayer only in response to a play action.
final class InlinePlayback: NSView {
    private static weak var current: InlinePlayback?
    private let start = NSButton(title: "", target: nil, action: nil)
    private let close = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill",
                                              accessibilityDescription: "Stop playback")!, target: nil, action: nil)
    private var file: Attachment?
    private weak var pictures: Pictures?
    private var media: PlaybackFile?
    private var loading: Task<Void, Never>?
    private var view: AVPlayerView?
    private var observer: NSKeyValueObservation?
    var player: AVPlayer? { view?.player }

    init() {
        super.init(frame: .zero)
        start.isBordered = false
        start.target = self
        start.action = #selector(begin)
        start.imagePosition = .imageLeft
        close.isBordered = false
        close.target = self
        close.action = #selector(stop)
        close.toolTip = "Stop playback"
        close.isHidden = true
        wantsLayer = true
        layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.10).cgColor
        layer?.cornerRadius = 8
        addSubview(start)
        addSubview(close)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ file: Attachment, pictures: Pictures) {
        if self.file != file || self.pictures !== pictures { stop() }
        self.file = file
        self.pictures = pictures
        if Self.current !== self { reset() }
    }

    private func reset() {
        close.isHidden = true
        start.isHidden = false
        start.isEnabled = true
        needsLayout = true
        start.imagePosition = file?.isVideo == true ? .imageAbove : .imageLeft
        start.title = file?.isVideo == true ? "  Play video" : "  Play audio"
        start.image = NSImage(systemSymbolName: "play.circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: file?.isVideo == true ? 36 : 20, weight: .medium))
    }

    @objc func begin() {
        guard let file, let pictures else { return }
        Self.current?.stop()
        Self.current = self
        start.isEnabled = false
        start.title = "  Loading…"
        close.isHidden = false
        needsLayout = true
        loading = Task { [weak self] in
            do {
                let source = try await file.playback(account: pictures.account)
                let options = [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue]
                let asset = AVURLAsset(url: source.url, options: options)
                guard try await asset.load(.isPlayable) else { throw CocoaError(.fileReadCorruptFile) }
                guard let self, !Task.isCancelled else { return }
                self.media = source
                self.show(AVPlayerItem(asset: asset))
            } catch {
                if !Task.isCancelled { self?.failed() }
            }
        }
    }

    private func show(_ item: AVPlayerItem) {
        let surface = AVPlayerView(frame: .zero)
        surface.controlsStyle = .inline
        let player = AVPlayer(playerItem: item)
        player.isMuted = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil
        surface.player = player
        observer = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in
                if self?.player?.currentItem === item { self?.failed() }
            }
        }
        view = surface
        addSubview(surface, positioned: .below, relativeTo: close)
        start.isHidden = true
        needsLayout = true
        player.play()
    }

    private func failed() {
        stop()
        start.title = "  Playback failed. Retry"
        needsLayout = true
    }

    @objc func stop() {
        if Self.current === self { Self.current = nil }
        loading?.cancel()
        loading = nil
        observer = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        view?.player = nil
        view?.removeFromSuperview()
        view = nil
        media = nil
        reset()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
    }

    override func layout() {
        super.layout()
        let width = min(bounds.width, start.intrinsicContentSize.width + 12)
        let height = min(bounds.height, start.intrinsicContentSize.height + (file?.isVideo == true ? 20 : 4))
        start.frame = NSRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2,
                             width: width, height: height)
        view?.frame = NSRect(x: 0, y: 0, width: max(0, bounds.width - 32), height: bounds.height)
        close.frame = NSRect(x: bounds.width - 32, y: bounds.height - 32, width: 32, height: 32)
    }
}
