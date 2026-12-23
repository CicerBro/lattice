import Sparkle
import SwiftUI

// Keep one controller alive even when the main window and Settings are closed.
private final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()
    private let controller: SPUStandardUpdaterController?
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    @Published private(set) var lastCheck: Date?

    var enabled: Bool { controller != nil }

    private init() {
        guard ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil,
              !CommandLine.arguments.contains("--preview"),
              Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil,
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else {
            controller = nil
            return
        }
        let service = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        controller = service
        service.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        service.updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        service.updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
    }

    func check() { controller?.checkForUpdates(nil) }

    func setAutomatic(_ enabled: Bool) {
        controller?.updater.automaticallyChecksForUpdates = enabled
    }
}

struct UpdateCommands: Commands {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if updates.enabled {
                Button("Check for Updates…", action: updates.check)
                    .disabled(!updates.canCheck)
            }
        }
    }
}

struct UpdateSettings: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lattice").font(.headline)
                    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                    Text("Version \(version)").foregroundStyle(.secondary)
                }
                Spacer()
                if updates.enabled {
                    Button("Check for Updates…", action: updates.check).disabled(!updates.canCheck)
                }
            }
            .padding(.vertical, 8)
        }
        if updates.enabled {
            Section {
                Toggle("Automatically check for updates", isOn: Binding(
                    get: { updates.automatic }, set: updates.setAutomatic
                )).toggleStyle(.switch)
                if let date = updates.lastCheck {
                    LabeledContent("Last checked", value: date.formatted(date: .abbreviated, time: .shortened))
                }
            } footer: {
                Text("Lattice checks GitHub Releases daily when enabled. You choose when to install an update.")
            }
        } else {
            Section {
                Label("Update checks are disabled in this build.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                Link("View GitHub Releases", destination: URL(string: "https://github.com/CicerBro/lattice/releases")!)
            }
        }
    }
}
