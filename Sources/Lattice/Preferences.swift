import SwiftUI

enum Theme: String, CaseIterable {
    case dark = "Dark", light = "Light", system = "System"
    var appearance: NSAppearance? {
        switch self {
        case .dark: NSAppearance(named: .darkAqua)
        case .light: NSAppearance(named: .aqua)
        case .system: nil
        }
    }
}

@Observable final class Preferences {
    private let defaults: UserDefaults?
    var pane: SettingsPane = .appearance
    private(set) var hiddenGroups: Set<SidebarGroup> {
        didSet { defaults?.set(hiddenGroups.map(\.rawValue).sorted(), forKey: "hiddenSidebarGroups") }
    }
    var visibleGroups: [SidebarGroup] {
        SidebarGroup.allCases.filter { !hiddenGroups.contains($0) }
    }
    subscript(shows group: SidebarGroup) -> Bool {
        get { !hiddenGroups.contains(group) }
        set {
            if newValue { hiddenGroups.remove(group) }
            else { hiddenGroups.insert(group) }
        }
    }
    var showRoomAvatars: Bool {
        didSet { defaults?.set(showRoomAvatars, forKey: "showRoomAvatars") }
    }
    var alerts: AlertMode {
        didSet { defaults?.set(alerts.rawValue, forKey: "alerts") }
    }
    nonisolated private static let previewKey = "showNotificationPreviews"
    var showNotificationPreviews: Bool {
        didSet { defaults?.set(showNotificationPreviews, forKey: Self.previewKey) }
    }

    // The Matrix callback runs off the main actor and can outlive the window.
    nonisolated static func notificationPreviewsEnabled() -> Bool {
        UserDefaults.standard.bool(forKey: previewKey)
    }
    var publicReceipts: Bool {
        didSet { defaults?.set(publicReceipts, forKey: "publicReceipts") }
    }
    var shareTyping: Bool {
        didSet { defaults?.set(shareTyping, forKey: "shareTyping") }
    }
    var showTopics: Bool {
        didSet { defaults?.set(showTopics, forKey: "showTopics") }
    }
    var theme: Theme {
        didSet {
            defaults?.set(theme.rawValue, forKey: "theme")
            NSApp.appearance = theme.appearance
        }
    }

    init(store: UserDefaults? = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil ? .standard : nil) {
        let hidden = store?.stringArray(forKey: "hiddenSidebarGroups") ?? []
        hiddenGroups = Set(hidden.compactMap(SidebarGroup.init(rawValue:)))
        alerts = AlertMode(rawValue: store?.string(forKey: "alerts") ?? "") ?? .off
        showNotificationPreviews = store?.bool(forKey: Self.previewKey) ?? false
        publicReceipts = store?.bool(forKey: "publicReceipts") ?? false
        shareTyping = store?.bool(forKey: "shareTyping") ?? false
        showRoomAvatars = store?.object(forKey: "showRoomAvatars") as? Bool ?? true
        showTopics = store?.object(forKey: "showTopics") as? Bool ?? true
        defaults = store
        theme = Theme(rawValue: store?.string(forKey: "theme") ?? "") ?? .dark
    }
}

enum SettingsPane: String, CaseIterable {
    case account = "Account", appearance = "Appearance", sidebar = "Sidebar"
    case activity = "Activity", shortcuts = "Shortcuts", updates = "Updates"

    var icon: String {
        switch self {
        case .account: "person.crop.circle.fill"
        case .appearance: "circle.lefthalf.filled"
        case .sidebar: "sidebar.left"
        case .activity: "bell.fill"
        case .shortcuts: "keyboard"
        case .updates: "arrow.triangle.2.circlepath.circle"
        }
    }
}

struct PreferencesView: View {
    @Bindable var preferences: Preferences
    let chat: Chat
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(preferences.pane.rawValue).font(.title2.bold()).padding(.horizontal, 20).padding(.top, 20)
                detail
            }
        }
        .frame(width: 748, height: 456)
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    }

    private var sidebar: some View {
        VStack(spacing: 4) {
            ForEach(SettingsPane.allCases, id: \.self) { pane in
                let selected = preferences.pane == pane
                Button { preferences.pane = pane } label: {
                    HStack(spacing: 8) {
                        if pane == .account, chat.joined {
                            Avatar(pictures: chat.pictures, url: chat.profile, title: String(chat.user.dropFirst()), size: 28)
                        } else {
                            Image(systemName: pane.icon).foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(pane == .appearance ? Color.indigo : .gray, in: RoundedRectangle(cornerRadius: 4))
                        }
                        Text(pane.rawValue).fontWeight(selected ? .semibold : .regular)
                        Spacer()
                    }
                    .padding(.horizontal, 8).frame(height: 40).contentShape(Rectangle())
                    .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(selected ? Color.white : .primary)
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                if pane == .account { Divider().padding(.vertical, 8) }
            }
            Spacer()
        }
        .padding(12).frame(width: 196)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var detail: some View {
        Form {
            switch preferences.pane {
            case .appearance:
                Section("Theme") {
                    HStack(spacing: 12) {
                        ForEach(Theme.allCases, id: \.self) { theme in
                            ThemeChoice(theme: theme, selected: preferences.theme == theme) {
                                preferences.theme = theme
                            }
                        }
                    }.padding(.vertical, 8)
                    .gridProbe("theme", area: "preferences")
                    .gridArea("preferences", inset: 0)
                }
                Section("Rooms") {
                    Toggle("Show avatars in the room list", isOn: $preferences.showRoomAvatars)
                    Toggle("Show topic in the room header", isOn: $preferences.showTopics)
                }.toggleStyle(.switch).tint(.accentColor)
            case .sidebar:
                Section {
                    ForEach(SidebarGroup.allCases, id: \.self) { group in
                        Toggle(isOn: $preferences[shows: group]) {
                            HStack(spacing: 12) {
                                Image(systemName: group.scope.symbol)
                                    .frame(width: 20).foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(group.label)
                                    Text(group.detail).font(.callout).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Built-in groups")
                } footer: {
                    Text("Hiding a group only removes its shortcut on this Mac. You can still find any room with ⌘K.")
                }
                .toggleStyle(.switch).tint(.accentColor)
            case .account:
                if chat.joined {
                    Group {
                        ProfileSection(chat: chat)
                        if let account = chat.account {
                            AccountSecurity(chat: chat, account: account)
                            DevicesSection(chat: chat, account: account)
                        } else {
                            Section("Security") {
                                Label("Sign in to verify this device or recover encrypted history.", systemImage: "lock.shield")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }.id(chat.account?.credentials.device)
                } else {
                    ContentUnavailableView("No account", systemImage: "person.crop.circle",
                                           description: Text("Sign in from the main window to see account details."))
                }
            case .activity:
                AlertSettings(preferences: preferences)
                Section("Typing") {
                    Toggle("Let others see when I’m typing", isOn: $preferences.shareTyping)
                        .toggleStyle(.switch)
                        .onChange(of: preferences.shareTyping) { _, enabled in
                            if !enabled { chat.members.typing(false) }
                        }
                }
                Section("Read receipts") {
                    Toggle("Share read receipts", isOn: $preferences.publicReceipts)
                        .toggleStyle(.switch)
                    Text("When off, your read position syncs privately between your devices. When on, other people can see when you’ve read messages.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            case .updates:
                UpdateSettings()
            case .shortcuts:
                Section("Navigation") {
                    LabeledContent("Open Settings", value: "⌘,")
                    LabeledContent("Find messages", value: "⌘F")
                    LabeledContent("Find a room", value: "⌘K")
                    LabeledContent("Close tab", value: "⌘W or ⌃W")
                    LabeledContent("Show or hide members", value: "⇧⌘M")
                }
                Section("Messages") {
                    LabeledContent("Send message or attachment", value: "Return")
                    LabeledContent("Insert a new line", value: "Shift + Return")
                    LabeledContent("Cancel reply", value: "Esc")
                }
            }
        }
        .formStyle(.grouped)
    }
}
