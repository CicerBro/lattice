import SwiftUI
import LatticeKit

// Keep the newest message in view as a file or reply expands the composer.
private final class TimelineScrollView: NSScrollView {
    override func setFrameSize(_ newSize: NSSize) {
        let table = documentView as? NSTableView
        let follow = newSize.height < frame.height && table.map {
            $0.bounds.height - $0.visibleRect.maxY < 2
        } == true
        super.setFrameSize(newSize)
        if follow, let table, table.numberOfRows > 0 {
            table.scrollRowToVisible(table.numberOfRows - 1)
        }
    }
}

struct MessageList: NSViewRepresentable {
    let chat: Chat
    let match: String?
    let change: (MessageChange) -> Void
    let unread: Bool
    let read: (String) -> Void
    let download: (Attachment) -> Void
    let react: (String, String) -> Void
    let pictures: Pictures
    let user: String
    let reply: (Quote) -> Void
    let posts: [Post]
    let jump: Int
    let loading, end: Bool
    let older: () -> Void

    func makeCoordinator() -> Driver { Driver() }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = TimelineScrollView()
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
        context.coordinator.navigation.attach(table, scroll: scroll)
        context.coordinator.position.observe(table, clip: scroll.contentView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = scroll.documentView as? NSTableView else { return }
        context.coordinator.update(self, table)
        let candidate = unread ? posts.last(where: { !$0.readMarker })?.receiptID : nil
        context.coordinator.position.update(candidate, report: read)
    }

    final class Driver: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let navigation = TimelineNavigation()
        let position = ReadingPosition()
        weak var chat: Chat?
        var posts = [Post]()
        var download: ((Attachment) -> Void)?
        var react: ((String, String) -> Void)?
        var pictures = Pictures()
        var user = ""
        var reply: ((Quote) -> Void)?
        var change: ((MessageChange) -> Void)?
        var match: String?
        var jump = -1
        private var textHeights = [String: (body: String, formatting: MessageFormatting?, width: CGFloat, height: CGFloat)]()
        private var measuredWidth: CGFloat = 0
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
            chat = model.chat
            download = model.download
            react = model.react
            pictures = model.pictures
            user = model.user
            change = model.change
            reply = model.reply
            load = model.older
            button.isEnabled = !model.loading && !model.end
            button.title = model.end ? "Start of conversation" : model.loading ? "Loading…" : "Load older messages"
            let switched = navigation.prepare(model, previous: posts, forced: model.jump != jump)
            let force = switched || model.jump != jump
            jump = model.jump
            if force || model.posts.isEmpty { textHeights.removeAll(keepingCapacity: false) }
            let visible = table.visibleRect
            let follow = force || posts.isEmpty || table.bounds.height - visible.maxY < 28
            let row = max(1, table.rows(in: visible).location)
            let anchor = row > 0 && row <= posts.count ? posts[row - 1].id : nil
            let delta = row <= posts.count ? visible.minY - table.rect(ofRow: row).minY : 0
            let incoming = model.posts
            let previous = posts
            posts = incoming
            let oldMatch = match
            match = model.match
            defer {
                navigation.reconcile(model)
                if oldMatch != match {
                    var indices = IndexSet()
                    if let oldMatch, let i = posts.firstIndex(where: { $0.id == oldMatch }) { indices.insert(i + 1) }
                    if let match, let i = posts.firstIndex(where: { $0.id == match }) {
                        indices.insert(i + 1)
                        table.scrollRowToVisible(i + 1)
                    }
                    table.reloadData(forRowIndexes: indices, columnIndexes: IndexSet(integer: 0))
                }
            }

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
            if navigation.isRestoring { return }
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
                    DispatchQueue.main.async { [weak table, weak self, jump] in
                        guard self?.jump == jump, let table, table.numberOfRows > 0 else { return }
                        table.scrollRowToVisible(table.numberOfRows - 1)
                    }
                }
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { posts.count + 1 }

        func grouped(_ i: Int) -> Bool {
            guard i > 0 else { return false }
            let previous = posts[i - 1], current = posts[i]
            // Delivery updates, edits and receipts must not add or remove a header.
            return !previous.readMarker && !current.readMarker && previous.sender == current.sender
                && abs(current.date.timeIntervalSince(previous.date)) < 120
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard let table = notification.object as? NSTableView else { return }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
        }

        func tableView(_ table: NSTableView, heightOfRow row: Int) -> CGFloat {
            guard row > 0, row <= posts.count else { return 48 }
            if posts[row-1].readMarker { return 20 }
            let columnWidth = table.tableColumns[0].width
            let post = posts[row-1]
            let width = max(80, columnWidth - 100 - ReadReceipts.width(for: post.readers.count))
            if measuredWidth != columnWidth {
                textHeights.removeAll(keepingCapacity: true)
                measuredWidth = columnWidth
            }
            // Prepending history changes row numbers. Only cache the text measurement.
            let height: CGFloat
            if let cached = textHeights[post.id], cached.width == width, cached.body == post.text, cached.formatting == post.formatting {
                height = cached.height
            } else {
                height = MessageText.height(of: post, width: width)
                if textHeights.count < 4096 || textHeights[post.id] != nil {
                    textHeights[post.id] = (post.text, post.formatting, width, height)
                }
            }
            let compact = grouped(row - 1)
            return height + MessageCell.bodyTop(compact: compact, quoted: post.quote != nil) + (compact ? 5 : 11)
                + (posts[row-1].attachment?.rowHeight ?? 0)
                + (posts[row-1].reactions.isEmpty ? 0 : 32)
                + (MessageCell.hasFooter(post, insideThread: navigation.insideThread) ? 28 : 0)
        }

        func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            if row == 0 { return historyHeader }
            guard row <= posts.count else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("post")
            let cell = table.makeView(withIdentifier: identifier, owner: nil) as? MessageCell ?? MessageCell()
            cell.identifier = identifier
            let post = posts[row-1]
            cell.searchHit = post.id == match
            cell.configure(post, grouped(row-1), user, pictures: pictures, insideThread: navigation.insideThread,
                           members: chat?.members)
            cell.portrait.load(cell.avatar.isHidden ? nil : post.avatar, from: pictures, radius: 20)
            cell.quotedPortrait.load(post.quote?.avatar, from: pictures, radius: 8)
            cell.media.download = download
            cell.media.configure(post.attachment, pictures: pictures)
            cell.reactions.toggle = { [weak self] key in
                if let event = post.eventID { self?.react?(event, key) }
            }
            cell.onAction = { [weak self] action in
                guard let self, let chat = self.chat else { return }
                switch action {
                case .reply: if let quote = post.reference { self.reply?(quote) }
                case .react: break // Presented by the row.
                case .edit, .remove: self.change?(MessageChange(post: post, deleting: action == .remove))
                case .copy:
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(post.text, forType: .string)
                case .thread: chat.openThread(post)
                case .jump: if let quote = post.quote { self.navigation.jumpToOriginal(quote.eventID) }
                case .retry: chat.retrySend(post)
                case .discard: chat.discardSend(post)
                case .view: if let file = post.attachment { chat.openAttachment(file) }
                case .save: if let file = post.attachment { chat.download(file) }
                }
            }
            return cell
        }
    }
}
