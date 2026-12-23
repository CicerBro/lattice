import AppKit
import LatticeKit

/// Only identifiers and geometry survive a room switch. The SDK still owns just one live timeline.
final class TimelineNavigation: NSObject {
    private struct Bookmark {
        let id: String
        let delta: CGFloat
    }

    private enum Target {
        case original(String), unread, resume(Bookmark)

        func matches(_ post: Post) -> Bool {
            switch self {
            case .original(let event): post.eventID == event || post.receiptID == event
            case .unread: post.readMarker
            case .resume(let mark): (post.eventID ?? post.id) == mark.id
            }
        }
    }

    private var bookmarks = [String: Bookmark]()
    private var current: String?
    private weak var session: Pictures?
    private weak var chat: Chat?
    private weak var table: NSTableView?
    private var pending: Target?
    private var paging: Task<Void, Never>?
    private var markerRow: Int?
    private var unread = false
    private let button = NSButton(title: "Jump to unread", target: nil, action: nil)
    var isRestoring: Bool { pending != nil }
    private(set) var insideThread = false

    func attach(_ table: NSTableView, scroll: NSScrollView) {
        self.table = table
        button.target = self
        button.action = #selector(jumpToUnread)
        button.bezelStyle = .rounded
        button.sizeToFit()
        button.frame.origin = NSPoint(x: 16, y: 8)
        button.isHidden = true
        scroll.addFloatingSubview(button, for: .vertical)
        NotificationCenter.default.addObserver(self, selector: #selector(updateButton),
                                                name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(cancelNavigation),
                                                name: NSScrollView.willStartLiveScrollNotification, object: scroll)
    }

    @objc private func updateButton() {
        guard let table else { return }
        if let row = markerRow, row < table.numberOfRows {
            button.isHidden = table.visibleRect.intersects(table.rect(ofRow: row))
        } else {
            button.isHidden = !unread || table.numberOfRows <= 1
        }
    }

    @objc private func cancelNavigation() {
        paging?.cancel()
        paging = nil
        pending = nil
        button.isEnabled = true
    }

    func prepare(_ model: MessageList, previous: [Post], forced: Bool) -> Bool {
        chat = model.chat
        insideThread = model.chat.threadRoot != nil
        let next = model.chat.selected.map(model.chat.draftKey)
        if session !== model.pictures {
            current = nil
            bookmarks.removeAll()
            session = model.pictures
        }
        guard next != current else {
            if forced { cancelNavigation() }
            return false
        }
        cancelNavigation()
        if let table, let current, !previous.isEmpty {
            bookmarks[current] = nil
            let visible = table.visibleRect
            let row = max(1, table.rows(in: visible).location)
            if !visible.isEmpty, table.bounds.height - visible.maxY > 28, row <= previous.count {
                let post = previous[row - 1]
                if bookmarks.count >= 128, let key = bookmarks.keys.first { bookmarks[key] = nil }
                bookmarks[current] = Bookmark(id: post.eventID ?? post.id, delta: visible.minY - table.rect(ofRow: row).minY)
            }
        }
        current = next
        pending = next.flatMap { bookmarks[$0] }.map(Target.resume)
        return true
    }

    func reconcile(_ model: MessageList) {
        markerRow = model.posts.firstIndex(where: \.readMarker).map { $0 + 1 }
        unread = model.unread && !insideThread && !model.end
        updateButton()
        if !model.posts.isEmpty, let target = pending {
            if !reveal(target, posts: model.posts), !model.loading { request(target) }
        }
    }

    @objc func jumpToUnread() { jump(.unread) }
    func jumpToOriginal(_ eventID: String) { jump(.original(eventID)) }

    private func jump(_ target: Target) {
        cancelNavigation()
        guard let table, let driver = table.delegate as? MessageList.Driver else { return }
        if !reveal(target, posts: driver.posts) {
            pending = target
            request(target)
        }
    }

    private func request(_ target: Target) {
        guard paging == nil, let chat else { return }
        button.isEnabled = false
        paging = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let found = await chat.loadHistory { $0.contains(where: target.matches) }
            guard !Task.isCancelled, let self else { return }
            self.paging = nil
            self.button.isEnabled = true
            // A successful load can precede SwiftUI's update. Reconcile once AppKit has those rows.
            if !found {
                self.pending = nil
                switch target {
                case .original: chat.notice = "Original message unavailable. Load more history and try again."
                case .unread: chat.notice = "No unread marker found in the last five pages."
                case .resume: break
                }
            }
        }
    }

    @discardableResult
    private func reveal(_ target: Target, posts: [Post]) -> Bool {
        guard let table, let index = posts.firstIndex(where: target.matches) else { return false }
        cancelNavigation()
        let row = index + 1
        let delta: CGFloat
        if case .resume(let mark) = target { delta = mark.delta } else { delta = -8 }
        table.scroll(NSPoint(x: 0, y: table.rect(ofRow: row).minY + delta))
        if case .original = target,
           let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? MessageCell {
            cell.flash()
        }
        updateButton()
        return true
    }
}
