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
    let body = MessageLabel(wrappingLabelWithString: "")
    let excerpt = MessageLink()
    let media = MediaButton()
    private(set) var playback: InlinePlayback?
    var mediaHeight: CGFloat = 0
    let reactions = Reactions()
    private(set) var receipts: ReadReceipts?
    let reactButton = PointingButton(image: NSImage(systemSymbolName: "face.smiling",
                                                    accessibilityDescription: "React")!, target: nil, action: nil)
    let replyButton = NSButton(image: NSImage(systemSymbolName: "arrowshape.turn.up.left.fill",
                                              accessibilityDescription: "Reply")!, target: nil, action: nil)
    var post: Post?
    var onAction: ((Action) -> Void)?
    var canChange = false
    var insideThread = false
    private var footer: MessageLink?
    private var discard: MessageLink?
    let more = NSButton(image: NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Message actions")!,
                                target: nil, action: nil)
    var compact = false
    var marker = false
    private var quotedName = ""
    private var quotedTint = NSColor.secondaryLabelColor
    var searchHit = false
    private var flashID: UUID?

    func flash() {
        let id = UUID()
        flashID = id
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.flashID == id else { return }
            self.flashID = nil
            self.needsDisplay = true
        }
    }
    var highlighted = false
    var canReply = false
    var hovering = false
    var offset: CGFloat { excerpt.isHidden ? 0 : 24 }

    static func bodyTop(compact: Bool, quoted: Bool) -> CGFloat {
        if compact { return quoted ? 39 : 0 }
        return quoted ? 63 : 39
    }

    @objc func replyNow() { if canReply { onAction?(.reply) } }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        more.isHidden = marker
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
        if searchHit || flashID != nil {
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
        excerpt.target = self
        excerpt.action = #selector(openOriginal)
        excerpt.toolTip = "Jump to original message"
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

    func configure(_ message: Post, _ grouped: Bool, _ user: String, pictures: Pictures, insideThread: Bool,
                   members: RoomMembers? = nil) {
        self.insideThread = insideThread
        if post?.id != message.id { flashID = nil }
        post = message
        needsDisplay = true
        marker = message.readMarker
        highlighted = message.sender != user && (message.quote?.sender == user || message.mentions.contains(user))
        canReply = message.eventID != nil
        canChange = canReply && message.sender == user
        configureFooter(message)
        receipts?.removeFromSuperview()
        receipts = nil
        if !message.readers.isEmpty, let members {
            let button = ReadReceipts(readers: message.readers, members: members, pictures: pictures)
            addSubview(button)
            receipts = button
        }
        reactions.eventID = message.eventID
        more.isHidden = marker || !hovering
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
        reactions.set(message.reactions, members: members)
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
            excerpt.title = quote.excerpt
        }
        let grouped = grouped || marker
        compact = grouped
        avatar.isHidden = grouped
        author.isHidden = grouped
        let failed = message.failedTransactionID != nil
        time.textColor = failed ? .systemRed : .secondaryLabelColor
        time.alignment = grouped ? .center : .left
        time.toolTip = grouped ? message.status : nil
        MessageText.configure(body, with: message)
        if grouped {
            time.stringValue = failed ? "Failed" : message.status ?? (message.edited ? "Edited" : "")
            time.isHidden = marker || time.stringValue.isEmpty
        } else {
            let tint = senderTint(message.sender)
            avatar.layer?.backgroundColor = tint.withAlphaComponent(0.19).cgColor
            initials.textColor = tint
            initials.stringValue = message.name.filter { $0 != "@" }.prefix(1).uppercased()
            author.configure(name: message.name, sender: message.sender, avatar: message.avatar,
                             pictures: pictures, tint: tint)
            time.isHidden = false
            time.stringValue = message.date.formatted(date: Calendar.current.isDateInToday(message.date) ? .omitted : .abbreviated,
                                                       time: .shortened) + (message.status.map { "  ·  " + $0 } ?? "")
            if message.edited { time.stringValue += "  ·  Edited" }
        }
        needsLayout = true
    }

    static func hasFooter(_ post: Post, insideThread: Bool) -> Bool {
        post.failedTransactionID != nil || (!insideThread && post.threadCount > 0 && post.eventID != nil)
    }

    private func configureFooter(_ message: Post) {
        let failed = message.failedTransactionID != nil
        discard?.isHidden = !failed
        guard Self.hasFooter(message, insideThread: insideThread) else { footer?.isHidden = true; return }
        func link() -> MessageLink {
            let button = MessageLink()
            button.target = self
            button.font = ChatType.font(13, weight: .medium)
            addSubview(button)
            return button
        }
        if footer == nil { footer = link() }
        footer?.isHidden = false
        footer?.action = failed ? #selector(retry) : #selector(openThread)
        footer?.contentTintColor = NSColor(Ink.accent)
        footer?.image = NSImage(systemSymbolName: failed ? "arrow.clockwise" : "bubble.left.and.bubble.right",
                                accessibilityDescription: nil)
        footer?.imagePosition = .imageLeft
        let replies = message.threadCount == 1 ? "1 reply" : "\(message.threadCount) replies"
        footer?.title = failed ? "  Retry sending" : "  \(replies) in thread"
        if failed && discard == nil {
            discard = link()
            discard?.title = "Discard…"
            discard?.contentTintColor = .systemRed
            discard?.action = #selector(confirmDiscard)
        }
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
        let top = Self.bodyTop(compact: compact, quoted: !excerpt.isHidden)
        let receiptWidth = ReadReceipts.width(for: post?.readers.count ?? 0)
        let actionEdge = bounds.width - (compact ? receiptWidth : 0)
        let actionY = compact ? top : 12
        more.frame = NSRect(x: actionEdge - 112, y: actionY, width: 28, height: 24)
        reactButton.frame = NSRect(x: actionEdge - 80, y: actionY, width: 28, height: 24)
        replyButton.frame = NSRect(x: actionEdge - 48, y: actionY, width: 28, height: 24)
        let bottom = bounds.height - (footer?.isHidden == false ? 28 : 0)
        footer?.frame = NSRect(x: 72, y: bottom - 4, width: min(212, max(80, bounds.width - 92)), height: 24)
        if discard?.isHidden == false {
            footer?.frame.size.width = 124
            discard?.frame = NSRect(x: 204, y: bottom - 4, width: 80, height: 24)
        }
        if let playback {
            let height = mediaHeight - 64
            playback.frame = NSRect(x: 72, y: bottom - (reactions.isHidden ? 60 : 92) - height,
                                    width: min(400, max(80, bounds.width - 100)), height: height)
        }
        media.layoutMedia(bottom: bottom - (reactions.isHidden ? 8 : 40), available: max(80, bounds.width - 100))
        reactions.frame = NSRect(x: 72, y: bottom - 32, width: max(80, bounds.width - 100), height: 24)
        let quoteWidth = min(bounds.width * 0.35, ceil(quotedAuthor.attributedTitle.size().width) + 2)
        quotedAuthor.frame = NSRect(x: 92, y: 15, width: quoteWidth, height: 20)
        excerpt.frame = NSRect(x: 96 + quoteWidth, y: 15, width: max(80, bounds.width - quoteWidth - 180), height: 20)
        avatar.frame = NSRect(x: 16, y: 17 + offset, width: 40, height: 40)
        portrait.frame = avatar.bounds
        quotedPortrait.frame = NSRect(x: 72, y: 17, width: 16, height: 16)
        initials.frame = NSRect(x: 0, y: 9, width: 40, height: 24)
        let width = min(max(60, bounds.width - 320), ceil(author.attributedTitle.size().width) + 2)
        author.frame = NSRect(x: x + 2, y: 15 + offset, width: width, height: 24)
        time.frame = compact
            ? NSRect(x: 4, y: top + 2, width: 64, height: 20)
            : NSRect(x: x + width + 8, y: 20 + offset, width: max(0, bounds.width - x - width - 18), height: 20)
        body.frame = NSRect(x: x, y: top, width: max(80, bounds.width - 92 - receiptWidth),
                            height: max(20, bottom - top - mediaHeight - (reactions.isHidden ? 0 : 32)))
        receipts?.frame = NSRect(x: bounds.width - 16 - receiptWidth, y: max(top, body.frame.maxY - 32),
                                 width: receiptWidth, height: 24)
    }
}
