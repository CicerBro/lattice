import SwiftUI
import LatticeKit

struct CreateVoiceRoomButton: View {
    let chat: Chat
    let space: Community
    @ViewState private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "plus").frame(width: 24, height: 24)
        }
        .foregroundStyle(Ink.secondary).pointerStyle(.link)
        .help("Browse or create voice channels").accessibilityLabel("Browse or create voice channels")
        .sheet(isPresented: $showing) { VoiceRoomSheet(chat: chat, space: space) }
    }
}

struct VoiceRoomSheet: View {
    let chat: Chat
    let space: Community
    @Environment(\.dismiss) private var dismiss
    @ViewState private var name = ""
    @ViewState private var issue: String?
    @ViewState private var unlinked: String?
    @ViewState private var allowed = false
    @ViewState private var working = false
    @ViewState private var loading = true
    @ViewState private var available = [AvailableVoiceRoom]()

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canCreate: Bool { chat.preview || allowed }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Voice channels", systemImage: "speaker.wave.2.fill").font(.title2.bold())
            Text("Join a channel in \(space.title). Your microphone and camera stay off until you join a call.")
                .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
            if loading && !chat.preview {
                ProgressView().controlSize(.small)
            } else if available.isEmpty {
                Text("No other voice channels found.").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(available) { room in
                            HStack {
                                Text(room.title).lineLimit(1)
                                Spacer()
                                Button("Join channel") { submit(room) }
                            }
                        }
                    }
                }.frame(maxHeight: 160)
            }
            if canCreate {
                Divider()
                Text("New voice channel").font(.headline)
                TextField("Channel name", text: $name).disabled(unlinked != nil)
                Text("Space members can join without an invitation. This room and its calls are not end-to-end encrypted.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let issue {
                Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if canCreate {
                    Button(unlinked == nil ? "Create channel" : "Retry linking") { submit(nil) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(title.isEmpty || title.utf8.count > 255)
                }
            }
        }
        .padding(24).frame(width: 440).presentationSizing(.fitted)
        .disabled(working).interactiveDismissDisabled(working)
        .task {
            defer { loading = false }
            guard let account = chat.account else { return }
            allowed = await account.canCreateVoiceRoom(in: space.id)
            do { available = try await account.availableVoiceRooms(in: space.id) }
            catch { issue = "Couldn’t load the Space directory." }
        }
    }

    private func open(_ id: String) {
        // A successful link can arrive before the next Space subscription
        // update. Keep the selection in this Space while sync catches up.
        if let index = chat.spaces.firstIndex(where: { $0.id == space.id }) {
            let current = chat.spaces[index]
            if !current.members.contains(id) {
                chat.spaces[index] = Community(current.id, current.title, current.members.union([id]), avatar: current.avatar)
            }
        }
        chat.openWhenJoined(id)
        dismiss()
    }

    private func submit(_ room: AvailableVoiceRoom?) {
        guard !working else { return }
        if chat.preview {
            var channel = Channel(UUID().uuidString, title)
            channel.isVoice = true
            chat.rooms.append(channel)
            open(channel.id)
            return
        }
        guard let account = chat.account else { return }
        working = true
        issue = nil
        Task {
            defer { working = false }
            do {
                let id: String
                if let room {
                    id = try await account.joinVoiceRoom(room)
                } else if let unlinked {
                    try await account.linkVoiceRoom(unlinked, to: space.id)
                    id = unlinked
                } else {
                    id = try await account.createVoiceRoom(named: title, in: space.id)
                }
                guard chat.account === account else { return }
                open(id)
            } catch VoiceRoomError.linkFailed(let id) {
                unlinked = id
                issue = "The channel was created but couldn’t be linked to this Space. Retry linking or find it in All rooms."
            } catch VoiceRoomError.permission {
                issue = "You no longer have permission to add rooms to this Space."
            } catch {
                issue = room == nil ? "Couldn’t save this channel. Check your connection and permissions." :
                    "Couldn’t join this channel. You might need an invitation."
            }
        }
    }
}
