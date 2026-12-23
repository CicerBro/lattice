import SwiftUI
import LatticeKit

struct Workspace: View {
    @Bindable var chat: Chat
    @Environment(Preferences.self) private var preferences
    @Environment(\.openSettings) private var openSettings
    @ViewState private var recent = [String]()
    @FocusState private var searching: Bool
    @ViewState private var confirmLogout = false
    @ViewState private var info = false
    @ViewState private var count = 500

    var body: some View {
        VStack(spacing: 0) {
            tabs.gridProbe("tabs", area: "chat")
            Divider()
            HStack(spacing: 0) {
                navigation.gridProbe("navigation", area: "chat")
                Divider()
                VStack(spacing: 0) {
                    if case .invited = chat.verification.phase {
                        HStack {
                            Label("Another device wants to verify this session.", systemImage: "lock.shield")
                            Spacer()
                            Button("Ignore") { Task { await chat.verification.cancel() } }
                            Button("Review") {
                                preferences.pane = .account
                                openSettings()
                            }
                        }.padding(12).background(Ink.selected)
                    }
                    if let notice = chat.notice {
                        HStack {
                            Text(notice)
                            Spacer()
                            Button("Dismiss") { chat.notice = nil }
                        }.padding(12).background(Ink.selected)
                    }
                    if let room = chat.current {
                        conversation(room)
                            .task(id: "\(room.id)/\(chat.retry)") { await chat.watch(room.id) }
                    } else {
                        ContentUnavailableView(chat.space == nil ? "No joined rooms yet" : "No joined rooms in this Space", systemImage: "number",
                                               description: Text("Rooms appear here as your account syncs."))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).gridProbe("conversation", area: "chat", edge: nil)
            }
        }
        .gridArea("chat", inset: 0)
        .task(id: chat.account?.credentials.device) {
            if let account = chat.account { await chat.verification.watch(account) }
        }
        .onChange(of: chat.verification.phase) { _, phase in
            if phase == .finished { chat.active?.retryDecryption(chat.posts) }
        }
        .onChange(of: chat.selected, initial: true) { _, value in
            guard let value, !recent.contains(value) else { return }
            recent.append(value)
            if recent.count > 3 { recent.removeFirst() }
        }
        .sheet(item: $chat.hub) { RoomHub(chat: chat, initial: $0) }
        .sheet(item: $chat.change) { MessageChangeSheet(chat: chat, change: $0) }
        .alert("Sign out of Matrix?", isPresented: $confirmLogout) {
            Button("Sign out", role: .destructive) { Task { await chat.end() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes your local message cache and device keys. Make sure you have a backup or another verified session.")
        }
        .disabled(chat.busy)
    }

    var tabs: some View {
        HStack(spacing: 8) {
            Button { searching = true } label: { Image(systemName: "magnifyingglass").frame(width: 32, height: 28) }
                .keyboardShortcut("k").help("Find a room (⌘K)")
            ForEach(recent, id: \.self) { id in
                if let room = chat.rooms.first(where: { $0.id == id }) {
                    Button { chat.select(id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "number")
                            Text(room.title).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .padding(.horizontal, 12).frame(maxWidth: 208).frame(height: 32)
                        .foregroundStyle(chat.selected == id ? Color.primary : Ink.secondary)
                        .background(chat.selected == id ? Ink.box : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }.pointerStyle(.link)
                }
            }
            Spacer(minLength: 4)
            if chat.preview {
                Button("Exit preview") { Task { await chat.end() } }.foregroundStyle(Ink.accent)
            } else if chat.connection == "Sync stopped" {
                Button("Reconnect") {
                    chat.notice = nil
                    if chat.syncingFailed, let account = chat.account { chat.begin(account) }
                    else { Task { await chat.directory?.start() } }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 92).padding(.trailing, 16)
        .frame(height: 38).background(Ink.rail).simultaneousGesture(WindowDragGesture()) // grid: ok measured Discord geometry
    }

    var navigation: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SpaceRail(chat: chat)
                Divider()
                VStack(spacing: 0) {
                    HStack {
                        Text(chat.space?.title ?? (chat.preview ? "All rooms" : String(chat.user.split(separator: ":", maxSplits: 1).last ?? "Matrix")))
                            .font(.system(size: 16, weight: .semibold, design: .rounded)).lineLimit(1)
                        Spacer()
                        Text("\(chat.filtered.count)").foregroundStyle(Ink.secondary).monospacedDigit()
                    }.padding(.horizontal, 16).frame(height: 49) // grid: ok measured Discord geometry
                    Divider()
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        TextField("Find a room", text: $chat.filter).textFieldStyle(.plain).focused($searching)
                        if !chat.filter.isEmpty {
                            Button { chat.filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Clear search")
                        } else { Text("⌘K").font(.caption) }
                    }.foregroundStyle(Ink.secondary).padding(.horizontal, 8).frame(height: 32)
                        .background(Ink.box, in: RoundedRectangle(cornerRadius: 8)).padding(12)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            Text(chat.pinnedOnly ? "Starred rooms" : "Text channels")
                                .font(.system(size: 14, weight: .regular, design: .rounded)).foregroundStyle(Ink.inactiveRoom)
                                .padding(.vertical, 8).padding(.leading, 8)
                            ForEach(chat.filtered) { room in
                                RoomButton(pictures: chat.pictures, room: room, selected: room.id == chat.selected,
                                           pinned: chat.pinned.contains(room.id)) { chat.select(room.id) }
                            }
                            if chat.filtered.isEmpty {
                                Text(chat.pinnedOnly ? "Star a room in its header to see it here." : "No matching rooms")
                                    .foregroundStyle(Ink.secondary).padding(8)
                            }
                            if chat.rooms.count >= count {
                                Button("More rooms") { chat.directory?.more(); count += 500 }.padding(8)
                            }
                        }.padding(.horizontal, 8)
                    }
                }.frame(width: 221) // grid: ok measured Discord geometry
            }
            HStack(spacing: 8) {
                Avatar(pictures: chat.pictures, url: chat.profile, title: String(chat.user.dropFirst()), size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(chat.user).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 4) {
                        Circle().fill(chat.connection == "Connected" ? .green : Ink.secondary).frame(width: 8, height: 8)
                        Text(chat.connection).font(.caption).foregroundStyle(Ink.secondary)
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    SettingsLink { Text("Settings…") }
                    Divider()
                    if chat.preview {
                        Button("Exit preview") { Task { await chat.end() } }
                    } else {
                        Button("Recover encrypted history…") { chat.recoveryOpen = true }
                        Button("Sign out…", role: .destructive) { confirmLogout = true }
                    }
                } label: { Image(systemName: "chevron.down").frame(width: 20, height: 28) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Account")
                    .accessibilityLabel("Account")
                SettingsLink {
                    Image(systemName: "gearshape.fill").font(.title3).frame(width: 28, height: 28)
                }.foregroundStyle(Ink.secondary).help("Settings (⌘,)").accessibilityLabel("Settings")
            }
            .padding(.horizontal, 12).frame(height: 56)
            .background(Ink.box, in: RoundedRectangle(cornerRadius: 8)).padding(6) // grid: ok measured Discord geometry
        }.buttonStyle(.plain).frame(width: 290).background(Ink.rail) // grid: ok measured Discord geometry
    }

    func conversation(_ room: Channel) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "number").foregroundStyle(Ink.secondary)
                Text(room.title).font(.system(size: 16, weight: .medium, design: .rounded)).lineLimit(1).layoutPriority(1)
                if preferences.showTopics, !room.topic.isEmpty { Text("·  " + room.topic).font(.system(size: 14, design: .rounded)).lineLimit(1).foregroundStyle(Ink.secondary) }
                Spacer(minLength: 0)
                Button { chat.find = chat.find == nil ? RoomFind() : nil } label: {
                    Image(systemName: "magnifyingglass")
                }.keyboardShortcut("f").help("Find messages (⌘F)").accessibilityLabel("Find messages")
                if chat.active?.encrypted == true {
                    Image(systemName: "lock.fill").foregroundStyle(.green).help("End-to-end encrypted")
                }
                Button {
                    chat.toggleFavourite(room.id)
                } label: {
                    Image(systemName: chat.pinned.contains(room.id) ? "star.fill" : "star")
                }.help(chat.pinned.contains(room.id) ? "Remove from favourites" : "Add to favourites")
                Button { info.toggle() } label: { Image(systemName: "info.circle") }
                    .help("Room details")
                    .popover(isPresented: $info) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(room.title).bold()
                            Text(room.id).textSelection(.enabled).font(.caption)
                            Text(room.topic)
                            Text(chat.preview ? "Local preview" : chat.active == nil ? "Connecting" :
                                 chat.active?.encrypted == true ? "End-to-end encrypted" : "Unencrypted")
                                .foregroundStyle(.secondary)
                        }.padding(20).frame(width: 300)
                    }
            }.font(.system(size: 16)).buttonStyle(.plain).padding(.horizontal, 16).frame(height: 49) // grid: ok measured Discord geometry
            Divider()
            if chat.posts.contains(where: \.needsKeys) {
                HStack(spacing: 12) {
                    Image(systemName: "lock.trianglebadge.exclamationmark").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Some message keys are missing").fontWeight(.semibold)
                        Text("Verify this device or restore your key backup in Account settings.")
                            .foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button("Account Settings") {
                        preferences.pane = .account
                        openSettings()
                    }
                    Button("Retry") { chat.active?.retryDecryption(chat.posts) }
                        .help("Try the available keys again")
                }.padding(12).background(Ink.box)
            }
            if let find = chat.find { FindBar(chat: chat, find: find) }
            MessageList(match: chat.find?.current, change: { chat.change = $0 }, unread: room.hasUnread, read: { event in
                chat.read(event, in: room.id, share: preferences.publicReceipts)
            }, download: chat.download, react: chat.react, pictures: chat.pictures, user: chat.user, reply: { quote in
                chat.replies[room.id] = quote
            }, posts: chat.posts, jump: chat.jump, loading: chat.loading, end: chat.historyEnd) {
                Task { await chat.older() }
            }
            .overlay {
                if chat.roomError {
                    Ink.canvas.overlay { Button("Retry opening this room") { chat.retry += 1 } }
                } else if !chat.preview && chat.active == nil {
                    Ink.canvas.overlay { ProgressView().controlSize(.small) }
                }
            }
            if let quote = chat.replies[room.id] {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                    Text("Replying to " + quote.name).fontWeight(.semibold).lineLimit(1)
                    Text(quote.excerpt).foregroundStyle(Ink.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { chat.replies[room.id] = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).help("Cancel reply").keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 12).frame(height: 32)
                .background(Ink.selected, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 8)
            }
            MessageBox(chat: chat, room: room)
        }
    }
}


private struct RoomButton: View {
    @Environment(Preferences.self) private var preferences
    let pictures: Pictures
    let room: Channel
    let selected, pinned: Bool
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if preferences.showRoomAvatars, let url = room.avatar {
                    Avatar(pictures: pictures, url: url, title: room.title, size: 20)
                } else { Image(systemName: "number") }
                Text(room.title).lineLimit(1)
                Spacer(minLength: 0)
                if pinned { Image(systemName: "star.fill").font(.caption).foregroundStyle(Ink.accent) }
                if room.mentions > 0 { UnreadBadge(count: room.mentions, mention: true) }
                else if room.unread > 0 { UnreadBadge(count: room.unread) }
            }
            .font(.system(size: 16, weight: room.hasUnread ? .semibold : selected ? .medium : .regular, design: .rounded))
            .foregroundStyle(selected || hover || room.hasUnread ? Color.primary : Ink.inactiveRoom)
            .padding(.horizontal, 8).frame(height: 32)
            .background(selected ? Ink.selected : hover ? Ink.box : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.pointerStyle(.link).onHover { hover = $0 }
            .help(room.hasUnread ? "\(room.title) · \(room.unread) unread · \(room.mentions) mentions" : room.title)
    }
}
