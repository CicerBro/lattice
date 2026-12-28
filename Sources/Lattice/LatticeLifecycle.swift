import AppKit

final class LatticeLifecycle: NSObject, NSApplicationDelegate {
    weak var chat: Chat?
    private var terminating = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) {
        LocalAlerts.shared.refreshBadge()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        guard !visible, let open = LocalAlerts.shared.openWindow else { return true }
        open(id: "main")
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminating else { return .terminateLater }
        guard let chat, chat.hasPendingDrafts || chat.voice.room != nil else { return .terminateNow }
        terminating = true
        let cleanup = Task {
            await chat.voice.leave()
            await chat.flushDrafts()
            finish(sender)
        }
        Task {
            // A stalled network leave must never prevent quitting.
            try? await Task.sleep(for: .seconds(5))
            guard terminating else { return }
            cleanup.cancel()
            finish(sender)
        }
        return .terminateLater
    }

    private func finish(_ sender: NSApplication) {
        guard terminating else { return }
        terminating = false
        sender.reply(toApplicationShouldTerminate: true)
    }
}
