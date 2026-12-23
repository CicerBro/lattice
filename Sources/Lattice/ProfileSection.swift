import SwiftUI
import UniformTypeIdentifiers
import LatticeKit

struct ProfileSection: View {
    let chat: Chat
    @ViewState private var editing = false

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Avatar(pictures: chat.pictures, url: chat.profile, title: chat.displayName ?? String(chat.user.dropFirst()), size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    if let name = chat.displayName, !name.isEmpty {
                        Text(name).font(.headline).lineLimit(1)
                    }
                    Text(chat.user).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Text(chat.connection).foregroundStyle(.secondary)
                }
                Spacer()
                if let account = chat.account {
                    Button("Edit Profile…") { editing = true }
                        .sheet(isPresented: $editing) { ProfileEditor(chat: chat, account: account) }
                }
            }.padding(.vertical, 8)
        }
    }
}

private struct ProfileEditor: View {
    let chat: Chat
    let account: Account
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name: String
    @ViewState private var selected: ProfileImage?
    @ViewState private var remove = false
    @ViewState private var choosing = false
    @ViewState private var working = false
    @ViewState private var notice: String?

    init(chat: Chat, account: Account) {
        self.chat = chat
        self.account = account
        _name = ViewState(initialValue: chat.displayName ?? "")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var renamed: Bool { trimmed != (chat.displayName ?? "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Edit profile").font(.title2.bold())
            HStack(spacing: 16) {
                if let selected {
                    Image(decorative: selected.preview, scale: 1)
                        .resizable().scaledToFill().frame(width: 80, height: 80).clipShape(Circle())
                } else {
                    Avatar(pictures: chat.pictures, url: remove ? nil : chat.profile,
                           title: trimmed.isEmpty ? String(chat.user.dropFirst()) : trimmed, size: 80)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(chat.user).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                    HStack {
                        Button("Choose Photo…") { choosing = true }
                        if selected != nil || remove {
                            Button("Undo") { selected = nil; remove = false }
                        } else if chat.profile != nil {
                            Button("Remove") { remove = true }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Display name").font(.headline)
                TextField("Display name", text: $name)
            }
            Text("Your name and photo may be visible to anyone on Matrix.").foregroundStyle(.secondary)
            if let notice { Text(notice).foregroundStyle(.red) }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }.keyboardShortcut(.defaultAction)
                    .disabled((renamed && trimmed.isEmpty) || (!renamed && selected == nil && !remove))
            }
        }
        .disabled(working)
        .fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(width: 448)
        .interactiveDismissDisabled(working)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image]) { result in
            working = true
            notice = nil
            Task {
                defer { working = false }
                do {
                    selected = try await ProfileImage.prepare(result.get())
                    remove = false
                } catch {
                    notice = "Choose a readable image up to 32 MB."
                }
            }
        }
    }

    private func save() {
        working = true
        notice = nil
        Task {
            defer { working = false }
            var changedName = false
            do {
                guard chat.account === account else { return }
                if renamed {
                    try await account.setDisplayName(trimmed)
                    guard chat.account === account else { return }
                    chat.displayName = trimmed
                    changedName = true
                }
                if remove || selected != nil {
                    let avatar = try await account.setProfileImage(selected)
                    guard chat.account === account else { return }
                    chat.profile = avatar
                }
                dismiss()
            } catch {
                notice = changedName ? "Your name was saved. The photo couldn’t be updated." : "Couldn’t update your profile. Try again."
            }
        }
    }
}
