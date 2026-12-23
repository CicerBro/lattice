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
            DeviceRows(currentID: account.credentials.device, devices: devices) { target = $0 }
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

struct DeviceRows: View {
    let currentID: String
    let devices: [AccountDevice]?
    let signOut: (AccountDevice) -> Void

    var body: some View {
        let current = devices?.first { $0.id == currentID }
        row(current, isCurrent: true)
        if let devices {
            ForEach(devices.filter { $0.id != currentID }) { device in
                row(device, isCurrent: false)
            }
        }
    }

    private func row(_ device: AccountDevice?, isCurrent: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isCurrent ? "Lattice for Mac (This Mac)" : device?.name ?? "Unknown device")
                    .fontWeight(.medium).lineLimit(1)
                Text(device?.id ?? currentID).font(.caption.monospaced()).textSelection(.enabled)
                if devices != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("Last IP").foregroundStyle(.secondary)
                        if let ip = device?.lastSeenIP {
                            Text(verbatim: ip).monospaced().textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("Unavailable").foregroundStyle(.secondary)
                        }
                    }.font(.caption)
                }
                if let seen = device?.lastSeen {
                    Text("Last seen \(seen.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if !isCurrent, let device {
                Button("Sign Out…") { signOut(device) }
                    .fixedSize().accessibilityLabel("Sign out \(device.name ?? device.id)")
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
