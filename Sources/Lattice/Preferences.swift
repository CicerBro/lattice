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
    var theme: Theme {
        didSet {
            defaults?.set(theme.rawValue, forKey: "theme")
            NSApp.appearance = theme.appearance
        }
    }

    init() {
        let store: UserDefaults? = ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil ? .standard : nil
        defaults = store
        theme = Theme(rawValue: store?.string(forKey: "theme") ?? "") ?? .dark
    }
}

struct PreferencesView: View {
    @Bindable var preferences: Preferences
    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $preferences.theme) {
                    ForEach(Theme.allCases, id: \.self) { theme in
                        Text(theme.rawValue).tag(theme)
                    }
                }.pickerStyle(.segmented).gridProbe("theme", area: "preferences")
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 148)
        .gridArea("preferences", inset: 0)
    }
}
