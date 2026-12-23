import SwiftUI
import LatticeKit

struct MessageList: NSViewRepresentable {
    let pictures: Pictures
    let user: String
    let reply: (Quote) -> Void
    let posts: [Post]
    let jump: Int
    let loading, end: Bool
    let older: () -> Void

    func makeCoordinator() -> Driver { Driver() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let table = NSTableView(frame: scroll.bounds)
        table.headerView = nil
        table.focusRingType = .none
        table.backgroundColor = .clear
        table.intercellSpacing = .zero
        table.style = .plain
        table.selectionHighlightStyle = .none
        let column = NSTableColumn(identifier: .init("text"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.autoresizingMask = [.width]
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? NSTableView else { return }
        context.coordinator.update(self, table)
    }

    final class Driver: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var posts = [Post]()
        var pictures = Pictures()
        var user = ""
        var reply: ((Quote) -> Void)?
        var jump = -1
        let button = NSButton(title: "Load older messages", target: nil, action: nil)
        private lazy var historyHeader: NSView = {
            let wrapper = NSView()
            wrapper.addSubview(button)
            button.target = self
            button.action = #selector(request)
            button.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([button.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                                         button.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor)])
            return wrapper
        }()
        var load: (() -> Void)?

        @objc func request() { load?() }

        func update(_ model: MessageList, _ table: NSTableView) {
            pictures = model.pictures
            user = model.user
            reply = model.reply
            load = model.older
            button.isEnabled = !model.loading && !model.end
            button.title = model.end ? "Start of conversation" : model.loading ? "Loading…" : "Load older messages"
            let force = model.jump != jump
            jump = model.jump
            let visible = table.visibleRect
            let follow = force || posts.isEmpty || table.bounds.height - visible.maxY < 28
            let row = max(1, table.rows(in: visible).location)
            let anchor = row > 0 && row <= posts.count ? posts[row - 1].id : nil
            let delta = row <= posts.count ? visible.minY - table.rect(ofRow: row).minY : 0
            let incoming = model.posts
            let previous = posts
            posts = incoming

            if previous.count == posts.count, !force {
                var changed = IndexSet()
                for i in posts.indices where previous[i] != posts[i] {
                    changed.insert(i + 1)
                    if i + 1 < posts.count { changed.insert(i + 2) }
                }
                guard !changed.isEmpty else { return }
                table.noteHeightOfRows(withIndexesChanged: changed)
                table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0))
            } else if !previous.isEmpty, posts.count > previous.count, posts.starts(with: previous) {
                table.insertRows(at: IndexSet(integersIn: (previous.count+1)...posts.count), withAnimation: [])
            } else {
                table.reloadData()
            }
            table.layoutSubtreeIfNeeded()
            if let anchor, !force, let index = posts.firstIndex(where: { $0.id == anchor }),
               index + 1 != row || !follow {
                let point = NSPoint(x: 0, y: table.rect(ofRow: index + 1).minY + delta)
                if let scroll = table.enclosingScrollView {
                    scroll.contentView.scroll(to: point)
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
            } else if follow {
                table.scrollRowToVisible(posts.count)
                if force || previous.isEmpty {
                    DispatchQueue.main.async { [weak table] in
                        guard let table, table.numberOfRows > 0 else { return }
                        table.scrollRowToVisible(table.numberOfRows - 1)
                    }
                }
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { posts.count + 1 }

        func grouped(_ i: Int) -> Bool {
            guard i > 0, posts[i].quote == nil, !posts[i].readMarker, posts[i].sender == posts[i-1].sender,
                  posts[i].status == nil, posts[i-1].status == nil else { return false }
            return abs(posts[i].date.timeIntervalSince(posts[i-1].date)) < 300
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard let table = notification.object as? NSTableView else { return }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
        }

        func tableView(_ table: NSTableView, heightOfRow row: Int) -> CGFloat {
            guard row > 0, row <= posts.count else { return 48 }
            if posts[row-1].readMarker { return 20 }
            let width = max(80, table.tableColumns[0].width - 100)
            let rect = (posts[row-1].text as NSString).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: MessageCell.font])
            return max(20, ceil(rect.height)) + (grouped(row-1) ? 5 : posts[row-1].quote == nil ? 50 : 74)
        }

        func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            if row == 0 { return historyHeader }
            guard row <= posts.count else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("post")
            let cell = table.makeView(withIdentifier: identifier, owner: nil) as? MessageCell ?? MessageCell()
            cell.identifier = identifier
            let post = posts[row-1]
            cell.configure(post, grouped(row-1), user)
            cell.portrait.load(cell.avatar.isHidden ? nil : post.avatar, from: pictures, radius: 20)
            cell.quotedPortrait.load(post.quote?.avatar, from: pictures, radius: 8)
            cell.onReply = { [weak self] in
                guard let target = post.reference else { return }
                self?.reply?(target)
            }
            return cell
        }
    }
}

final class MessageCell: NSView {
    override var isFlipped: Bool { true }
    static let font = NSFont.systemFont(ofSize: 16)
    let avatar = NSView()
    let portrait = PictureView()
    let quotedPortrait = PictureView()
    let initials = NSTextField(labelWithString: "")
    let author = NSTextField(labelWithString: "")
    let time = NSTextField(labelWithString: "")
    let body = NSTextField(wrappingLabelWithString: "")
    let excerpt = NSTextField(labelWithString: "")
    let replyButton = NSButton(image: NSImage(systemSymbolName: "arrowshape.turn.up.left.fill",
                                              accessibilityDescription: "Reply")!, target: nil, action: nil)
    var onReply: (() -> Void)?
    var compact = false
    var marker = false
    private var quotedName = ""
    private var quotedTint = NSColor.secondaryLabelColor
    var highlighted = false
    var canReply = false
    var hovering = false
    var offset: CGFloat { excerpt.isHidden ? 0 : 24 }

    @objc func replyNow() { if canReply { onReply?() } }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        replyButton.isHidden = !canReply
    }
    override func mouseExited(with event: NSEvent) {
        hovering = false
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
        if highlighted {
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
        [avatar, author, time, body, excerpt, replyButton].forEach { addSubview($0) }
        excerpt.lineBreakMode = .byTruncatingTail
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
        author.font = .systemFont(ofSize: 16, weight: .semibold)
        author.lineBreakMode = .byTruncatingTail
        time.font = .systemFont(ofSize: 12, weight: .medium)
        time.textColor = .secondaryLabelColor
        body.font = Self.font
        body.isSelectable = true
        body.maximumNumberOfLines = 0
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ message: Post, _ grouped: Bool, _ user: String) {
        needsDisplay = true
        marker = message.readMarker
        highlighted = message.sender != user && (message.quote?.sender == user || message.mentions.contains(user))
        canReply = message.eventID != nil
        replyButton.isHidden = !hovering || !canReply
        body.isHidden = marker
        excerpt.isHidden = message.quote == nil
        if let quote = message.quote {
            quotedName = quote.name
            quotedTint = senderTint(quote.sender)
            let name = quote.name.hasPrefix("@") || quote.sender.isEmpty ? quote.name : "@" + quote.name
            let line = NSMutableAttributedString(string: name + "  ", attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
                .foregroundColor: quotedTint])
            line.append(NSAttributedString(string: quote.excerpt, attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.labelColor]))
            excerpt.attributedStringValue = line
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
            author.stringValue = message.name
            author.toolTip = message.sender
            author.textColor = tint
            time.stringValue = message.date.formatted(date: Calendar.current.isDateInToday(message.date) ? .omitted : .abbreviated,
                                                       time: .shortened) + (message.status.map { "  ·  " + $0 } ?? "")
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
        replyButton.frame = NSRect(x: bounds.width - 48, y: compact ? 0 : 12, width: 28, height: 24)
        excerpt.frame = NSRect(x: x + 20, y: 15, width: max(80, bounds.width - 148), height: 20)
        avatar.frame = NSRect(x: 16, y: 17 + offset, width: 40, height: 40)
        portrait.frame = avatar.bounds
        quotedPortrait.frame = NSRect(x: 72, y: 17, width: 16, height: 16)
        initials.frame = NSRect(x: 0, y: 9, width: 40, height: 24)
        let width = min(max(60, bounds.width - 320), ceil(author.attributedStringValue.size().width) + 6)
        author.frame = NSRect(x: x, y: 16 + offset, width: width, height: 24)
        time.frame = NSRect(x: x + width + 8, y: 20 + offset, width: max(0, bounds.width - x - width - 18), height: 20)
        let top: CGFloat = compact ? 0 : 39 + offset
        body.frame = NSRect(x: x, y: top, width: max(80, bounds.width - 92), height: max(20, bounds.height - top))
    }
}
