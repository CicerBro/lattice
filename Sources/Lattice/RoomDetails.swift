import LatticeKit
import SwiftUI

struct RoomDetails: View {
    let chat: Chat
    let room: Channel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name: String
    @ViewState private var topic: String
    @ViewState private var user = ""
    @ViewState private var notice: String?
    @ViewState private var working = false
    @ViewState private var leaving = false
    @ViewState private var originalAlerts: RoomAlerts?
    @ViewState private var alerts = RoomAlerts.inherit
    @ViewState private var loadFailed = false

    init(chat: Chat, room: Channel) {
        self.chat = chat
        self.room = room
        _name = ViewState(initialValue: room.title)
        _topic = ViewState(initialValue: room.topic)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Avatar(pictures: chat.pictures, url: room.avatar, title: room.title, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(room.title).font(.title2.bold()).lineLimit(1)
                    Text(room.id).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                }
                Spacer()
                Text(chat.preview ? "Preview" : chat.active == nil ? "Connecting" :
                     chat.active?.encrypted == true ? "Encrypted" : "Unencrypted").foregroundStyle(.secondary)
            }
            Divider()
            Text("Name").font(.headline)
            TextField("Room name", text: $name).disabled(!chat.preview && !room.canRename)
            Text("Topic").font(.headline)
            TextField("Add a topic", text: $topic, axis: .vertical)
                .lineLimit(2...4).disabled(!chat.preview && !room.canSetTopic)
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                if loadFailed {
                    HStack {
                        Text("Couldn’t load room notifications.")
                        Button("Retry") { Task { await loadAlerts() } }
                    }
                } else {
                    Picker("Notifications", selection: $alerts) {
                        ForEach(RoomAlerts.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.disabled(originalAlerts == nil)
                    Text("Applies across Matrix clients. Settings → Activity controls alerts on this Mac.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .task(id: room.id) { await loadAlerts() }
            if chat.preview || room.canInvite {
                Divider()
                Text("Invite someone").font(.headline)
                HStack {
                    TextField("@name:example.org", text: $user)
                    Button("Send invitation") { run(.invite) }
                        .disabled(!user.hasPrefix("@") || !user.contains(":") || chat.preview)
                }
            }
            if let notice { Text(notice).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                Button("Leave room…", role: .destructive) { leaving = true }
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { run(.save) }.keyboardShortcut(.defaultAction)
                    .disabled((name != room.title && name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ||
                              (name == room.title && topic == room.topic && !changedAlerts))
            }
        }
        .textFieldStyle(.roundedBorder).padding(24).frame(width: 496)
        .disabled(working).interactiveDismissDisabled(working)
        .alert("Leave \(room.title)?", isPresented: $leaving) {
            Button("Cancel", role: .cancel) {}
            Button("Leave", role: .destructive) { run(.leave) }
        } message: { Text("You may need an invitation to join again.") }
    }

    private enum Action { case save, invite, leave }

    private var changedAlerts: Bool { originalAlerts != nil && originalAlerts != alerts }

    private func loadAlerts() async {
        loadFailed = false
        originalAlerts = nil
        do {
            if let account = chat.account {
                let loaded = try await account.roomAlerts(room.id)
                guard !Task.isCancelled, chat.account === account else { return }
                alerts = loaded
            } else { alerts = room.alerts }
            originalAlerts = alerts
        } catch { if !Task.isCancelled { loadFailed = true } }
    }

    private func run(_ action: Action) {
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                if action == .leave, chat.voice.room?.id == room.id { await chat.voice.leave() }
                if let account = chat.account {
                    switch action {
                    case .save:
                        if changedAlerts {
                            try await account.setRoomAlerts(alerts, for: room.id)
                            if chat.account === account, let i = chat.rooms.firstIndex(where: { $0.id == room.id }) {
                                chat.rooms[i].alerts = alerts
                            }
                            originalAlerts = alerts
                        }
                        if name != room.title || topic != room.topic {
                            try await account.updateRoom(room.id, name: name == room.title ? nil : name,
                                                         topic: topic == room.topic ? nil : topic)
                        }
                    case .invite:
                        try await account.invite(user, to: room.id)
                        notice = "Invitation sent."
                        user = ""
                        return
                    case .leave: try await account.leave(room.id)
                    }
                } else if chat.preview, let i = chat.rooms.firstIndex(where: { $0.id == room.id }) {
                    if action == .leave {
                        chat.rooms.remove(at: i)
                        chat.ensureSelection()
                    } else {
                        if changedAlerts { chat.rooms[i].alerts = alerts }
                        if name != room.title || topic != room.topic {
                            chat.rooms[i].title = name
                            chat.rooms[i].topic = topic
                        }
                    }
                }
                dismiss()
            } catch { notice = "Couldn’t complete the request. Check room permissions and your connection." }
        }
    }
}
