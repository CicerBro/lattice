import SwiftUI
import LatticeKit

struct DevicesSection: View {
    let chat: Chat
    let account: Account
    @ViewState private var devices: [AccountDevice]?
    @ViewState private var refresh = 0
    @ViewState private var failed = false
    @ViewState private var target: AccountDevice?

    var body: some View {
        Section("Devices") {
            LabeledContent("This Mac", value: account.credentials.device).textSelection(.enabled)
            if let devices {
                ForEach(devices.filter { $0.id != account.credentials.device }) { device in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.name ?? "Unknown device").lineLimit(1)
                            Text(device.id).font(.caption.monospaced()).textSelection(.enabled)
                            if let seen = device.lastSeen {
                                Text("Last seen \(seen.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Sign Out…") { target = device }
                            .accessibilityLabel("Sign out \(device.name ?? device.id)")
                    }
                }
            }
            HStack {
                if failed { Text("Couldn’t load your devices.").foregroundStyle(.secondary) }
                else if devices == nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("Refresh Devices", systemImage: "arrow.clockwise") { refresh += 1 }
                    .disabled(devices == nil && !failed)
            }
        }
        .task(id: refresh) {
            failed = false
            devices = nil
            do {
                let updated = try await account.accountDevices()
                if !Task.isCancelled { devices = updated }
            } catch { if !Task.isCancelled { failed = true } }
        }
        .sheet(item: $target) { device in
            DeviceLogout(chat: chat, account: account, device: device) {
                devices?.removeAll { $0.id == device.id }
                refresh += 1
            }
        }
    }
}

private struct DeviceLogout: View {
    let chat: Chat
    let account: Account
    let device: AccountDevice
    let completed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var challenge: DeviceChallenge?
    @ViewState private var password = ""
    @ViewState private var notice: String?
    @ViewState private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sign out this device?").font(.title2.bold())
            VStack(alignment: .leading, spacing: 4) {
                Text(device.name ?? "Unknown device").font(.headline).lineLimit(2)
                Text(device.id).monospaced().textSelection(.enabled)
            }
            Text("This device will lose access to your Matrix account. Make sure another device can read your encrypted history before continuing.")
            if challenge != nil {
                SecureField("Matrix password for \(account.credentials.user)", text: $password)
            }
            if let notice { Text(notice).foregroundStyle(.red) }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sign Out", role: .destructive) { confirm() }
                    .disabled(challenge != nil && password.isEmpty)
            }
        }
        .disabled(working)
        .fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(width: 440)
        .interactiveDismissDisabled(working)
        .onDisappear { password = "" }
    }

    private func confirm() {
        guard !working, chat.account === account else { return }
        let secret = password
        password = ""
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                if let challenge {
                    try await account.finishDeviceLogout(challenge, password: secret)
                } else if let required = try await account.signOutDevice(device.id) {
                    challenge = required
                    return
                }
                completed()
                dismiss()
            } catch DeviceLogoutError.unsupported {
                notice = "Your server requires a different sign-in method. Manage devices in another Matrix client."
            } catch DeviceLogoutError.rejected {
                challenge = nil
                notice = "Authentication failed. Check your password and try again."
            } catch {
                notice = "Couldn’t confirm sign-out. Close this window and refresh your devices."
            }
        }
    }
}
