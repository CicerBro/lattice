import SwiftUI
import LatticeKit

struct AccountSecurity: View {
    let chat: Chat
    let account: Account
    @ViewState private var status: DeviceSecurity?
    @ViewState private var refresh = 0
    @ViewState private var setup = false
    @ViewState private var restore = false

    private var trust: String {
        switch status?.trust {
        case .verified: "Verified"
        case .unverified: "Unverified"
        case .unknown: "Unknown"
        case nil: "Checking…"
        }
    }

    private func historyAdvice(_ status: DeviceSecurity) -> String {
        if status.hasBackup == false {
            return "No server backup was found. Keep any device that can read these messages signed in. Check backup settings there before creating a new backup."
        }
        if status.hasBackup == nil { return "Couldn’t check your backup. Check your connection and refresh." }
        if status.recovery == .enabled {
            return "Some keys are still missing. Retry in the room. A backup may not contain every message key."
        }
        return "A password signs you in. To read older messages, verify with an existing session or enter your saved recovery key."
    }

    private var backup: String {
        switch status?.hasBackup {
        case true: "Available"
        case false: "No backup"
        default: status == nil ? "Checking…" : "Unavailable"
        }
    }

    var body: some View {
        Section("Security") {
            LabeledContent("This device", value: trust)
            VerificationPanel(model: chat.verification, phase: chat.verification.phase,
                              canRequest: status != nil && status?.trust != .verified)
            LabeledContent("Encrypted key backup", value: backup)
            if let status, chat.posts.contains(where: \.needsKeys) {
                Text(historyAdvice(status)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if status?.canSetUp == true {
                    Button("Set Up Recovery…") { setup = true }
                } else if status?.recovery == .enabled {
                    Label("Recovery enabled", systemImage: "checkmark.shield")
                } else if status != nil {
                    Button("Use Recovery Key…") { restore = true }
                }
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { refresh += 1 }
                    .disabled(status == nil)
            }
        }
        .onChange(of: chat.verification.phase) { _, phase in
            if phase == .finished {
                refresh += 1
            }
        }
        .task(id: refresh) {
            status = nil
            let updated = await account.security()
            if !Task.isCancelled { status = updated }
        }
        .sheet(isPresented: $setup, onDismiss: { refresh += 1 }) {
            RecoverySetup(account: account)
        }
        .sheet(isPresented: $restore, onDismiss: { refresh += 1 }) { Recovery(chat: chat) }
    }
}

private struct RecoverySetup: View {
    let account: Account
    @Environment(\.dismiss) private var dismiss
    @ViewState private var key: String?
    @ViewState private var working = false
    @ViewState private var saved = false
    @ViewState private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let key {
                Text("Save your recovery key").font(.title2.bold())
                Text("Save this key in a password manager. Anyone with the key and access to your account can recover encrypted history. Lattice won’t show it again.")
                Text(key).font(.body.monospaced()).textSelection(.enabled).padding(12)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                Toggle("I’ve saved my recovery key", isOn: $saved)
                HStack {
                    Spacer()
                    Button("Done") {
                        self.key = nil
                        dismiss()
                    }.disabled(!saved).keyboardShortcut(.defaultAction)
                }
            } else {
                Text("Set up recovery").font(.title2.bold())
                Text("Back up encrypted message keys on your homeserver. You’ll get a recovery key to save before you close this window.")
                if failed { Text("Couldn’t set up recovery. Close this window and refresh your account status.").foregroundStyle(.red) }
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(working ? "Setting up…" : "Set Up Recovery") {
                        working = true
                        Task {
                            defer { working = false }
                            do { key = try await account.setUpRecovery() }
                            catch { failed = true }
                        }
                    }.disabled(failed)
                }.disabled(working)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(width: 440)
        .interactiveDismissDisabled(working || key != nil)
    }
}
