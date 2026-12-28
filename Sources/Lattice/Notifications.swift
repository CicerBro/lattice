import SwiftUI
import LatticeKit
import UserNotifications

enum AlertMode: String, CaseIterable {
    case off = "Off", mentions = "Mentions only", directAndMentions = "DMs and mentions", all = "All allowed messages"

    func includesMessages(isDirect: Bool) -> Bool {
        self == .all || (self == .directAndMentions && isDirect)
    }
}

struct AlertFilter {
    private var recent = [String]()

    mutating func accepts(_ event: String, mention: Bool, isDirect: Bool = false, mode: AlertMode,
                          visible: Bool, muted: Bool = false) -> Bool {
        guard !recent.contains(event) else { return false }
        if recent.count == 128 { recent.removeFirst() }
        recent.append(event)
        guard !muted, !visible, mode != .off else { return false }
        return mention || mode.includesMessages(isDirect: isDirect)
    }
}

final class LocalAlerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalAlerts()
    weak var preferences: Preferences?
    weak var chat: Chat?
    var openWindow: OpenWindowAction?
    var viewingChat = false
    private var pending: (device: String, room: String, thread: String?)?
    private var badgeCount: UInt64 = 0 {
        didSet { if oldValue != badgeCount { refreshBadge() } }
    }

    func refreshBadge() {
        guard badgeCount > 0 else {
            NSApp.dockTile.badgeLabel = nil
            return
        }
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            let allowed = settings.authorizationStatus == .authorized && settings.badgeSetting == .enabled
            NSApp.dockTile.badgeLabel = allowed && badgeCount > 0 ? String(badgeCount) : nil
        }
    }

    func listen(_ service: DirectorySync, device: String) async {
        // Follow the sync lifetime, including when the main window is closed.
        let badge = Task {
            let counts = Observations { self.chat?.badgeCount(for: self.preferences?.alerts ?? .off) ?? 0 }
            for await count in counts {
                guard !Task.isCancelled, chat?.directory === service else { return }
                badgeCount = count
            }
        }
        defer { badge.cancel() }
        var filter = AlertFilter()
        for await alert in service.alerts {
            guard !Task.isCancelled, let chat, chat.directory === service else { return }
            let visible = viewingChat && NSApp.isActive && NSApp.keyWindow?.occlusionState.contains(.visible) == true
                && chat.selected == alert.room && chat.threadRoot == alert.thread
            guard filter.accepts(alert.event, mention: alert.mention, isDirect: alert.isDirect, mode: preferences?.alerts ?? .off,
                                 visible: visible, muted: chat.mutes.contains(alert.room)) else { continue }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body(showPreview: preferences?.showNotificationPreviews == true)
            if alert.noisy { content.sound = .default }
            content.threadIdentifier = alert.thread ?? alert.room
            content.userInfo = ["room": alert.room, "device": device]
            if let thread = alert.thread { content.userInfo["thread"] = thread }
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
        await open(room, device: device, thread: info["thread"] as? String)
    }

    private func open(_ room: String, device: String, thread: String?) {
        pending = (device, room, thread)
        NSApp.activate()
        openWindow?(id: "main")
        route()
    }

    // A cold launch can deliver the click before the first room list.
    func route() {
        guard let pending, let chat, let device = chat.account?.credentials.device else { return }
        guard device == pending.device else { self.pending = nil; return }
        if chat.openAlert(pending.room, thread: pending.thread) { self.pending = nil }
    }

    func clear() {
        pending = nil
        badgeCount = 0
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}

extension Chat {
    func badgeCount(for mode: AlertMode) -> UInt64 {
        guard mode != .off else { return 0 }
        return rooms.reduce(0) { total, room in
            // Matrix already applies push rules and includes mentions in the notification count.
            let count = mode.includesMessages(isDirect: room.isDirect) ? room.unreadNotifications : room.mentions
            return count > 0 && !mutes.contains(room.id) ? total + count : total
        }
    }

    func openAlert(_ room: String, thread: String? = nil) -> Bool {
        guard rooms.contains(where: { $0.id == room }) else { return false }
        filter = ""
        select(room)
        if let thread { openThread(root: thread) }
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
            Toggle("Show message previews", isOn: $preferences.showNotificationPreviews)
                .toggleStyle(.switch)
            Text("Previews can show message text on the Lock Screen. Alerts continue until you quit Lattice.")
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
            let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            denied = allowed != true
            preferences.alerts = denied ? .off : mode
            requesting = false
        }
    }
}
