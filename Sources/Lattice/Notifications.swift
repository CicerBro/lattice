import SwiftUI
import LatticeKit
import UserNotifications

enum AlertMode: String, CaseIterable {
    case off = "Off", mentions = "Mentions only", all = "All allowed messages"
}

struct AlertFilter {
    private var recent = [String]()

    mutating func accepts(_ event: String, mention: Bool, mode: AlertMode, visible: Bool) -> Bool {
        guard !recent.contains(event) else { return false }
        if recent.count == 128 { recent.removeFirst() }
        recent.append(event)
        return !visible && (mode == .all || (mode == .mentions && mention))
    }
}

final class LocalAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalAlerts()
    weak var preferences: Preferences?
    weak var chat: Chat?
    var openWindow: OpenWindowAction?
    var viewingChat = false
    private var pending: (device: String, room: String)?

    func listen(_ service: DirectorySync, device: String) async {
        var filter = AlertFilter()
        for await alert in service.alerts {
            guard !Task.isCancelled, let chat, chat.directory === service else { return }
            let visible = viewingChat && NSApp.isActive && chat.selected == alert.room
            guard filter.accepts(alert.event, mention: alert.mention, mode: preferences?.alerts ?? .off,
                                 visible: visible) else { continue }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.mention ? "You were mentioned" : "New message"
            if alert.noisy { content.sound = .default }
            content.threadIdentifier = alert.room
            content.userInfo = ["room": alert.room, "device": device]
            let request = UNNotificationRequest(identifier: alert.event, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let room = info["room"] as? String, let device = info["device"] as? String else { return }
        await open(room, device: device)
    }

    private func open(_ room: String, device: String) {
        pending = (device, room)
        NSApp.activate()
        openWindow?(id: "main")
        route()
    }

    // A cold launch can deliver the click before the first room list.
    func route() {
        guard let pending, let chat, let device = chat.account?.credentials.device else { return }
        guard device == pending.device else { self.pending = nil; return }
        if chat.openAlert(pending.room) { self.pending = nil }
    }

    func clear() {
        pending = nil
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}

extension Chat {
    func openAlert(_ room: String) -> Bool {
        guard rooms.contains(where: { $0.id == room }) else { return false }
        filter = ""
        select(room)
        jump += 1
        return true
    }
}

struct AlertSettings: View {
    @Bindable var preferences: Preferences
    @ViewState private var requesting = false
    @ViewState private var denied = false

    var body: some View {
        Section("Notifications") {
            Picker("Notify me", selection: Binding(get: { preferences.alerts }, set: choose)) {
                ForEach(AlertMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.disabled(requesting)
            Text("While Lattice is running, alerts follow your Matrix rules and show the room name without message text.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if denied {
                Text("Allow notifications for Lattice in System Settings → Notifications.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task {
            guard preferences.alerts != .off, ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil else { return }
            denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
    }

    private func choose(_ mode: AlertMode) {
        denied = false
        if mode == .off {
            preferences.alerts = .off
            LocalAlerts.shared.clear()
            return
        }
        requesting = true
        Task {
            let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            denied = allowed != true
            preferences.alerts = denied ? .off : mode
            requesting = false
        }
    }
}
