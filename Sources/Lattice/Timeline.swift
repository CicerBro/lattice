import SwiftUI
import LatticeKit

struct MessageList: NSViewRepresentable {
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
        var jump = -1
        var button = NSButton(title: "Load older messages", target: nil, action: nil)
        var load: (() -> Void)?

        @objc func request() { load?() }

        func update(_ model: MessageList, _ table: NSTableView) {
            load = model.older
            button.target = self
            button.action = #selector(request)
            button.isEnabled = !model.loading && !model.end
            button.title = model.end ? "Start of conversation" : model.loading ? "Loading…" : "Load older messages"
            let force = model.jump != jump
            jump = model.jump
            let visible = table.visibleRect
            let follow = force || posts.isEmpty || table.bounds.height - visible.maxY < 28
            let row = max(1, table.row(at: visible.origin))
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
                table.scroll(NSPoint(x: 0, y: table.rect(ofRow: index + 1).minY + delta))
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
            guard i > 0, posts[i].sender == posts[i-1].sender,
                  posts[i].status == nil, posts[i-1].status == nil else { return false }
            return abs(posts[i].date.timeIntervalSince(posts[i-1].date)) < 300
        }

        func tableViewColumnDidResize(_ notification: Notification) {
            guard let table = notification.object as? NSTableView else { return }
            table.noteHeightOfRows(withIndexesChanged: IndexSet(integersIn: 0..<table.numberOfRows))
        }

        func tableView(_ table: NSTableView, heightOfRow row: Int) -> CGFloat {
            guard row > 0, row <= posts.count else { return 48 }
            let width = max(80, table.tableColumns[0].width - 100)
            let rect = (posts[row-1].text as NSString).boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: MessageCell.font])
            return max(20, ceil(rect.height)) + (grouped(row-1) ? 5 : 50)
        }

        func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            if row == 0 {
                let wrapper = NSView()
                wrapper.addSubview(button)
                button.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([button.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                                             button.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor)])
                return wrapper
            }
            guard row <= posts.count else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("post")
            let cell = table.makeView(withIdentifier: identifier, owner: nil) as? MessageCell ?? MessageCell()
            cell.identifier = identifier
            cell.configure(posts[row-1], grouped(row-1))
            return cell
        }
    }
}

final class MessageCell: NSView {
    override var isFlipped: Bool { true }
    static let font = NSFont.systemFont(ofSize: 16)
    let avatar = NSView()
    let initials = NSTextField(labelWithString: "")
    let author = NSTextField(labelWithString: "")
    let time = NSTextField(labelWithString: "")
    let body = NSTextField(wrappingLabelWithString: "")
    var compact = false

    init() {
        super.init(frame: .zero)
        [avatar, author, time, body].forEach { addSubview($0) }
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = 20
        avatar.layer?.masksToBounds = true
        avatar.addSubview(initials)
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

    func configure(_ message: Post, _ grouped: Bool) {
        compact = grouped
        avatar.isHidden = grouped
        author.isHidden = grouped
        time.isHidden = grouped
        body.stringValue = message.text
        if !grouped {
            let hash = message.sender.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }
            let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let tint = NSColor(calibratedHue: CGFloat(hash)/360, saturation: dark ? 0.53 : 0.78,
                               brightness: dark ? 1 : 0.60, alpha: 1)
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

    override func layout() {
        super.layout()
        let x: CGFloat = 70
        avatar.frame = NSRect(x: 16, y: 17, width: 40, height: 40)
        initials.frame = NSRect(x: 0, y: 9, width: 40, height: 24)
        let width = min(max(60, bounds.width - 320), ceil(author.attributedStringValue.size().width) + 6)
        author.frame = NSRect(x: x, y: 16, width: width, height: 24)
        time.frame = NSRect(x: x + width + 8, y: 20, width: max(0, bounds.width - x - width - 18), height: 20)
        let top: CGFloat = compact ? 0 : 39
        body.frame = NSRect(x: x, y: top, width: max(80, bounds.width - 92), height: max(20, bounds.height - top))
    }
}
