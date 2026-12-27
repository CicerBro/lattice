import LatticeKit
import SwiftUI

enum RoomTask: String, CaseIterable, Identifiable {
    var id: String { rawValue }
    case direct = "Direct message", create = "Create room", join = "Join room", invites = "Invitations"
    case spaces = "Spaces", discover = "Discover"

    var hint: String {
        switch self {
        case .direct: "@name:example.org"
        case .create: "Room name"
        case .join: "#alias:example.org or !room:example.org"
        case .invites, .spaces, .discover: ""
        }
    }

    var action: String {
        switch self {
        case .direct: "Start chat"
        case .create: "Create"
        case .join: "Join"
        case .invites, .spaces, .discover: ""
        }
    }
}

struct RoomHub: View {
    let chat: Chat
    @Environment(\.dismiss) private var dismiss
    @ViewState private var task: RoomTask
    @ViewState private var browseSpaces = false
    @ViewState private var input = ""
    @ViewState private var working = false
    @ViewState private var error: String?
    @FocusState private var focused: Bool

    init(chat: Chat, initial: RoomTask) {
        self.chat = chat
        _task = ViewState(initialValue: initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Rooms and Spaces").font(.title2.bold())
            Picker("Action", selection: $task) {
                ForEach(RoomTask.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            if task == .invites {
                invitations
            } else if task == .spaces {
                JoinedSpaces(chat: chat) {
                    browseSpaces = true
                    task = .discover
                }
            } else if task == .discover {
                Discovery(chat: chat, spaces: browseSpaces) { perform(discovered: $0) }
            } else {
                TextField(task.hint, text: $input).focused($focused)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                if task != .join {
                    Label(task == .direct ? "Open an encrypted chat or invite this person to a new one." :
                          "This room will be private and encrypted.", systemImage: "lock.fill")
                        .foregroundStyle(.secondary)
                }
            }
            if chat.preview { Text("Local preview only. No invitations will be sent.").foregroundStyle(.secondary) }
            if let error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                if !task.action.isEmpty {
                    Button(task.action) { perform() }.keyboardShortcut(.defaultAction)
                        .disabled(value.isEmpty)
                }
            }
        }
        .onAppear { focused = true }
        .onChange(of: task) { _, value in
            input = ""
            error = nil
            focused = true
            if value != .discover { browseSpaces = false }
        }
        .padding(24).frame(width: 568).disabled(working).interactiveDismissDisabled(working)
        .presentationSizing(.fitted)
    }

    private var value: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var invitations: some View {
        if chat.invitations.isEmpty {
            Text("No pending invitations").foregroundStyle(.secondary).frame(height: 60)
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(chat.invitations) { invite in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(invite.title).bold().lineLimit(1)
                                Text(invite.inviter ?? invite.id).font(.caption).lineLimit(1)
                                    .truncationMode(.middle).foregroundStyle(.secondary).help(invite.id)
                            }
                            Spacer()
                            Button("Decline") { perform(invite, accept: false) }
                            Button("Accept") { perform(invite) }.buttonStyle(.borderedProminent)
                        }
                    }
                }
            }.frame(height: min(224, CGFloat(chat.invitations.count) * 56))
        }
    }

    private func perform(_ invite: Channel? = nil, accept: Bool = true, discovered: PublicRoom? = nil) {
        if (task == .direct && (!value.hasPrefix("@") || !value.contains(":"))) ||
            (task == .join && !value.hasPrefix("#") && !value.hasPrefix("!")) {
            error = "Enter a full Matrix address such as \(task.hint)."
            return
        }
        working = true
        error = nil
        Task {
            defer { working = false }
            do {
                let id: String
                if let account = chat.account {
                    switch task {
                    case .direct: id = try await account.directChat(with: value)
                    case .create: id = try await account.makeRoom(name: value)
                    case .join: id = try await account.join(value)
                    case .spaces: return
                    case .discover:
                        guard let discovered else { return }
                        id = try await account.join(discovered.id)
                    case .invites:
                        guard let invite else { return }
                        try await account.respond(invite.id, accept: accept)
                        id = invite.id
                    }
                    guard chat.account === account else { return }
                } else if chat.preview {
                    id = invite?.id ?? discovered?.id ?? UUID().uuidString
                    chat.invitations.removeAll { $0.id == id }
                    if accept {
                        let title = invite?.title ?? discovered?.title ?? value
                        if discovered?.isSpace == true || invite?.isSpace == true {
                            chat.spaces.append(Community(id, title, []))
                        } else {
                            var channel = Channel(id, title)
                            channel.isDirect = task == .direct
                            chat.rooms.append(channel)
                        }
                    }
                } else { return }
                if accept {
                    chat.openWhenJoined(id)
                    dismiss()
                }
            } catch { self.error = "Couldn’t complete that request. Check the address, permissions and connection." }
        }
    }
}
