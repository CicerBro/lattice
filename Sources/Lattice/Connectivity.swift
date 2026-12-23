import AppKit
import LatticeKit
import Network

extension Chat {
    func reconnect() { connectivity.schedule(after: .zero) }
}

/// The SDK already handles ordinary offline retries. Restart its existing service
/// after a network handoff or wake, and back off if syncing explicitly stops.
final class Connectivity: NSObject {
    private weak var chat: Chat?
    private var monitor: NWPathMonitor?
    private var previousPath: NWPath?
    private var pending: Task<Void, Never>?
    private var restarting: Task<Void, Never>?
    private var retrySeconds = 2

    func observe(_ chat: Chat) {
        self.chat = chat
        guard monitor == nil, ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { @Sendable [weak self, weak monitor] path in
            Task { @MainActor in
                guard let self, let monitor, monitor === self.monitor else { return }
                defer { self.previousPath = path }
                guard let previousPath = self.previousPath, path != previousPath, path.status == .satisfied else { return }
                self.resume()
            }
        }
        monitor.start(queue: .main)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(resume),
                                                         name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc func resume() { schedule(after: .seconds(1)) }

    func update(_ status: String) {
        if status == "Connected" {
            retrySeconds = 2
        } else if status == "Sync stopped" {
            schedule(after: .seconds(retrySeconds), onlyIfStopped: true)
            retrySeconds = min(60, retrySeconds * 2)
        }
    }

    func schedule(after delay: Duration, onlyIfStopped: Bool = false) {
        guard chat != nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            await self?.restarting?.value
            guard !Task.isCancelled, let self, let chat = self.chat, let account = chat.account,
                  !onlyIfStopped || chat.connection == "Sync stopped" else { return }
            guard let service = chat.directory else {
                if chat.connection == "Sync stopped" { chat.startSync(account) }
                return
            }
            self.restarting = Task {
                // Both listeners and room subscriptions belong to this service.
                // Keep them attached across the restart.
                await service.stop()
                guard !Task.isCancelled, chat.directory === service else { return }
                await service.start()
            }
        }
    }

    func cancel() async {
        chat = nil
        monitor?.cancel()
        monitor = nil
        previousPath = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        pending?.cancel()
        pending = nil
        restarting?.cancel()
        await restarting?.value
        restarting = nil
        retrySeconds = 2
    }
}
