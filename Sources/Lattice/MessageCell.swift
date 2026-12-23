import AppKit
import LatticeKit

final class MessageCell: NSView {
    override var isFlipped: Bool { true }
    let avatar = NSView()
    let portrait = PictureView()
    let quotedPortrait = PictureView()
    let initials = NSTextField(labelWithString: "")
    let author = SenderButton()
    let quotedAuthor = SenderButton()
    let time = NSTextField(labelWithString: "")
    let body = NSTextField(wrappingLabelWithString: "")
    let excerpt = NSTextField(labelWithString: "")
    let media = MediaButton()
    private(set) var playback: InlinePlayback?
    var mediaHeight: CGFloat = 0
    let reactions = Reactions()
    let reactButton = NSButton(image: NSImage(systemSymbolName: "face.smiling",
                                              accessibilityDescription: "React")!, target: nil, action: nil)
    let replyButton = NSButton(image: NSImage(systemSymbolName: "arrowshape.turn.up.left.fill",
                                              accessibilityDescription: "Reply")!, target: nil, action: nil)
    var change: ((Bool) -> Void)?
    private var canChange = false
    private var editable = false
    private let more = NSButton(image: NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Message actions")!,
                                target: nil, action: nil)
    var onReply: (() -> Void)?
    var compact = false
    var marker = false
    private var quotedName = ""
    private var quotedTint = NSColor.secondaryLabelColor
    var searchHit = false
    var highlighted = false
    var canReply = false
    var hovering = false
    var offset: CGFloat { excerpt.isHidden ? 0 : 24 }

    @objc func replyNow() { if canReply { onReply?() } }

    @objc private func actions() {
        let menu = NSMenu()
        if editable {
            menu.addItem(withTitle: "Edit message…", action: #selector(editText), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: "Remove message…", action: #selector(removeText), keyEquivalent: "").target = self
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: more.bounds.height), in: more)
    }

    @objc private func editText() { change?(false) }
    @objc private func removeText() { change?(true) }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        more.isHidden = !canChange
        reactButton.isHidden = !canReply
        replyButton.isHidden = !canReply
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
        more.isHidden = true
        reactButton.isHidden = true
        replyButton.isHidden = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if marker {
            NSColor.systemRed.setFill()
            NSRect(x: 16, y: 10, width: bounds.width - 80, height: 1).fill()
            ("NEW" as NSString).draw(at: NSPoint(x: bounds.width - 56, y: 3),
                withAttributes: [.font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.systemRed])
            return
        }
        if searchHit {
            NSColor.systemIndigo.withAlphaComponent(0.25).setFill()
            bounds.fill()
        } else if highlighted {
            let amber = NSColor(srgbRed: 0.918, green: 0.596, blue: 0, alpha: 1)
            amber.withAlphaComponent(0.09).setFill()
            NSRect(x: 0, y: 0, width: bounds.width - 16, height: bounds.height).fill()
            amber.setFill()
            NSRect(x: 0, y: 0, width: 2, height: bounds.height).fill()
        }
        if !excerpt.isHidden {
            NSColor.secondaryLabelColor.withAlphaComponent(0.4).setStroke()
            let line = NSBezierPath()
            line.lineWidth = 2
            line.move(to: NSPoint(x: 36, y: 37))
            line.line(to: NSPoint(x: 36, y: 31))
            line.curve(to: NSPoint(x: 42, y: 25), controlPoint1: NSPoint(x: 36, y: 27),
                       controlPoint2: NSPoint(x: 38, y: 25))
            line.line(to: NSPoint(x: 68, y: 25))
            line.stroke()
            quotedTint.withAlphaComponent(0.24).setFill()
            NSBezierPath(ovalIn: NSRect(x: 72, y: 17, width: 16, height: 16)).fill()
            let letter = String(quotedName.drop(while: { $0 == "@" }).prefix(1)).uppercased() as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 10), .foregroundColor: quotedTint]
            let size = letter.size(withAttributes: attributes)
            letter.draw(at: NSPoint(x: 80 - size.width / 2, y: 25 - size.height / 2), withAttributes: attributes)
        }
    }

    init() {
        super.init(frame: .zero)
        [avatar, author, time, body, excerpt, quotedAuthor, replyButton].forEach { addSubview($0) }
        excerpt.lineBreakMode = .byTruncatingTail
        more.target = self
        more.action = #selector(actions)
        more.isBordered = false
        more.toolTip = "Message actions"
        addSubview(more)
        addSubview(media)
        addSubview(reactions)
        addSubview(reactButton)
        reactButton.target = reactions
        reactButton.action = #selector(Reactions.showMenu(_:))
        reactButton.isBordered = false
        reactButton.toolTip = "Add reaction"
        replyButton.target = self
        replyButton.action = #selector(replyNow)
        replyButton.isBordered = false
        replyButton.toolTip = "Reply"
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .mouseEnteredAndExited, .activeInKeyWindow],
                                       owner: self, userInfo: nil))
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 20
        avatar.layer?.masksToBounds = true
        avatar.addSubview(initials)
        avatar.addSubview(portrait)
        addSubview(quotedPortrait)
        initials.alignment = .center
        initials.font = .systemFont(ofSize: 17, weight: .bold)
        excerpt.font = ChatType.font(14)
        time.font = ChatType.font(12)
        time.textColor = .secondaryLabelColor
        body.font = ChatType.body
        body.isSelectable = true
        body.maximumNumberOfLines = 0
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ message: Post, _ grouped: Bool, _ user: String, pictures: Pictures) {
        needsDisplay = true
        marker = message.readMarker
        highlighted = message.sender != user && (message.quote?.sender == user || message.mentions.contains(user))
        canReply = message.eventID != nil
        canChange = canReply && message.sender == user
        editable = message.editable
        more.isHidden = !canChange || !hovering
        mediaHeight = message.attachment?.rowHeight ?? 0
        if let file = message.attachment, file.playable {
            if playback == nil {
                let controls = InlinePlayback()
                addSubview(controls)
                playback = controls
            }
            playback?.configure(file, pictures: pictures)
        } else if let playback {
            playback.stop()
            playback.removeFromSuperview()
            self.playback = nil
        }
        reactions.set(message.reactions)
        reactions.isHidden = message.reactions.isEmpty
        reactButton.isHidden = !hovering || !canReply
        replyButton.isHidden = !hovering || !canReply
        body.isHidden = marker
        excerpt.isHidden = message.quote == nil
        quotedAuthor.isHidden = excerpt.isHidden
        if let quote = message.quote {
            quotedName = quote.name
            quotedTint = senderTint(quote.sender)
            quotedAuthor.configure(name: quote.name, sender: quote.sender, avatar: quote.avatar,
                                   pictures: pictures, tint: quotedTint, quoted: true)
            excerpt.stringValue = quote.excerpt
        }
        let grouped = grouped || marker
        compact = grouped
        avatar.isHidden = grouped
        author.isHidden = grouped
        time.isHidden = grouped
        body.stringValue = message.text
        if !grouped {
            let tint = senderTint(message.sender)
            avatar.layer?.backgroundColor = tint.withAlphaComponent(0.19).cgColor
            initials.textColor = tint
            initials.stringValue = message.name.filter { $0 != "@" }.prefix(1).uppercased()
            author.configure(name: message.name, sender: message.sender, avatar: message.avatar,
                             pictures: pictures, tint: tint)
            time.stringValue = message.date.formatted(date: Calendar.current.isDateInToday(message.date) ? .omitted : .abbreviated,
                                                       time: .shortened) + (message.status.map { "  ·  " + $0 } ?? "")
            if message.edited { time.stringValue += "  ·  Edited" }
            if message.readers > 0 { time.stringValue += "  ·  Read by \(message.readers)" }
        }
        needsLayout = true
    }

    func senderTint(_ sender: String) -> NSColor {
        let hash = sender.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        return NSColor(calibratedHue: CGFloat(hash)/360, saturation: dark ? 0.53 : 0.78,
                       brightness: dark ? 1 : 0.60, alpha: 1)
    }

    override func layout() {
        super.layout()
        let x: CGFloat = 70
        more.frame = NSRect(x: bounds.width - 112, y: compact ? 0 : 12, width: 28, height: 24)
        reactButton.frame = NSRect(x: bounds.width - 80, y: compact ? 0 : 12, width: 28, height: 24)
        if let playback {
            let height = mediaHeight - 64
            playback.frame = NSRect(x: 72, y: bounds.height - (reactions.isHidden ? 60 : 92) - height,
                                    width: min(400, max(80, bounds.width - 100)), height: height)
        }
        media.layoutMedia(bottom: bounds.height - (reactions.isHidden ? 8 : 40), available: max(80, bounds.width - 100))
        reactions.frame = NSRect(x: 72, y: bounds.height - 32, width: max(80, bounds.width - 100), height: 24)
        replyButton.frame = NSRect(x: bounds.width - 48, y: compact ? 0 : 12, width: 28, height: 24)
        let quoteWidth = min(bounds.width * 0.35, ceil(quotedAuthor.attributedTitle.size().width) + 2)
        quotedAuthor.frame = NSRect(x: 92, y: 15, width: quoteWidth, height: 20)
        excerpt.frame = NSRect(x: 96 + quoteWidth, y: 15, width: max(80, bounds.width - quoteWidth - 180), height: 20)
        avatar.frame = NSRect(x: 16, y: 17 + offset, width: 40, height: 40)
        portrait.frame = avatar.bounds
        quotedPortrait.frame = NSRect(x: 72, y: 17, width: 16, height: 16)
        initials.frame = NSRect(x: 0, y: 9, width: 40, height: 24)
        let width = min(max(60, bounds.width - 320), ceil(author.attributedTitle.size().width) + 2)
        author.frame = NSRect(x: x + 2, y: 15 + offset, width: width, height: 24)
        time.frame = NSRect(x: x + width + 8, y: 20 + offset, width: max(0, bounds.width - x - width - 18), height: 20)
        let top: CGFloat = compact ? 0 : 39 + offset
        body.frame = NSRect(x: x, y: top, width: max(80, bounds.width - 92), height: max(20, bounds.height - top - mediaHeight - (reactions.isHidden ? 0 : 32)))
    }
}
