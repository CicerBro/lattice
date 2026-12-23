import AppKit
import LatticeKit

/// Only the end of the foreground timeline can advance a receipt.
final class ReadingPosition: NSObject {
    private weak var table: NSTableView?
    private var candidate: String?
    private var pending: Task<Void, Never>?
    private var report: ((String) -> Void)?

    private let isForeground: (NSWindow) -> Bool

    init(isForeground: @escaping (NSWindow) -> Bool = { $0.isKeyWindow && $0.occlusionState.contains(.visible) }) {
        self.isForeground = isForeground
    }

    func observe(_ table: NSTableView, clip: NSClipView) {
        self.table = table
        clip.postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(recheck), name: NSView.boundsDidChangeNotification, object: clip)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didChangeOcclusionStateNotification] {
            center.addObserver(self, selector: #selector(recheck), name: name, object: nil)
        }
    }

    func update(_ id: String?, report: @escaping (String) -> Void) {
        self.report = report
        if id != candidate {
            candidate = id
            recheck()
        }
    }

    private var atEnd: Bool {
        guard let table, let window = table.window, isForeground(window),
              !table.visibleRect.isEmpty, table.numberOfRows > 1 else { return false }
        let bottom = table.rect(ofRow: table.numberOfRows - 1).maxY
        return bottom <= table.visibleRect.maxY + 1
    }

    @objc func recheck() {
        pending?.cancel()
        guard let candidate, atEnd else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(650)) } catch { return }
            guard let self, self.atEnd, candidate == self.candidate else { return }
            self.report?(candidate)
        }
    }
}

extension Chat {
    func read(_ event: String, in room: String, share: Bool) {
        guard selected == room, let index = rooms.firstIndex(where: { $0.id == room }),
              rooms[index].hasUnread, posts.last(where: { !$0.readMarker })?.receiptID == event else { return }
        if preview {
            rooms[index].unread = 0
            rooms[index].mentions = 0
            rooms[index].markedUnread = false
        } else if let active, lastReceipt[room] != event {
            lastReceipt[room] = event
            Task {
                do { try await active.read(through: event, share: share) }
                catch {
                    if lastReceipt[room] == event { lastReceipt[room] = nil }
                    if self.active === active { notice = "Couldn’t update your read position." }
                }
            }
        }
    }
}
