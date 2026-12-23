import SwiftUI
import LatticeKit

struct Workspace: View {
    @Bindable var chat: Chat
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
                        ContentUnavailableView("No joined rooms yet", systemImage: "number",
                                               description: Text("Rooms appear here as your account syncs."))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).gridProbe("conversation", area: "chat", edge: nil)
            }
        }
        .gridArea("chat", inset: 0)
        .onChange(of: chat.selected, initial: true) { _, value in
            guard let value, !recent.contains(value) else { return }
            recent.append(value)
            if recent.count > 3 { recent.removeFirst() }
        }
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
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 12).frame(maxWidth: 208).frame(height: 32)
                        .foregroundStyle(chat.selected == id ? Color.primary : Ink.secondary)
                        .background(chat.selected == id ? Ink.box : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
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
                VStack(spacing: 12) {
                    Button { chat.pinnedOnly = false; chat.filter = "" } label: {
                        Mark().frame(width: 40, height: 40)
                    }.help("All rooms").accessibilityLabel("All rooms")
                    Divider().frame(width: 32)
                    Button { chat.pinnedOnly.toggle() } label: {
                        Image(systemName: chat.pinnedOnly ? "star.fill" : "star")
                            .font(.system(size: 18)).foregroundStyle(chat.pinnedOnly ? Ink.accent : .primary)
                            .frame(width: 40, height: 40)
                            .background(Ink.box, in: RoundedRectangle(cornerRadius: 12))
                    }.help("Starred rooms").accessibilityLabel("Starred rooms")
                    Spacer()
                }.padding(.top, 8).frame(width: 68)
                Divider()
                VStack(spacing: 0) {
                    HStack {
                        Text(chat.preview ? "Studio" : String(chat.user.split(separator: ":", maxSplits: 1).last ?? "Matrix"))
                            .font(.system(size: 16, weight: .bold)).lineLimit(1)
                        Spacer()
                        Text("\(chat.rooms.count)").foregroundStyle(Ink.secondary).monospacedDigit()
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
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.secondary)
                                .padding(.vertical, 8).padding(.leading, 8)
                            ForEach(chat.filtered) { room in
                                RoomButton(room: room, selected: room.id == chat.selected,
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
                Text(String(chat.user.dropFirst().prefix(1)).uppercased())
                    .font(.headline).frame(width: 32, height: 32).background(.indigo.gradient, in: Circle()).foregroundStyle(.white)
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
                } label: { Image(systemName: "gearshape.fill").font(.title3) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Account")
            }
            .padding(.horizontal, 12).frame(height: 56)
            .background(Ink.box, in: RoundedRectangle(cornerRadius: 8)).padding(6) // grid: ok measured Discord geometry
        }.buttonStyle(.plain).frame(width: 290).background(Ink.rail) // grid: ok measured Discord geometry
    }

    func conversation(_ room: Channel) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "number").foregroundStyle(Ink.secondary)
                Text(room.title).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
                if !room.topic.isEmpty { Text("·  " + room.topic).lineLimit(1).foregroundStyle(Ink.secondary) }
                Spacer(minLength: 0)
                if chat.active?.encrypted == true {
                    Image(systemName: "lock.fill").foregroundStyle(.green).help("End-to-end encrypted")
                }
                Button {
                    if !chat.pinned.insert(room.id).inserted { chat.pinned.remove(room.id) }
                } label: {
                    Image(systemName: chat.pinned.contains(room.id) ? "star.fill" : "star")
                }.help("Toggle star for this session")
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
            MessageList(user: chat.user, reply: { quote in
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
            HStack(spacing: 12) {
                Composer(roomID: room.id, replyID: chat.replies[room.id]?.eventID, text: Binding(get: { chat.drafts[room.id] ?? "" },
                                       set: { chat.drafts[room.id] = $0 }),
                         placeholder: "Message #\(room.title)") { chat.send(room.id) }
                Button { chat.send(room.id) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                }.disabled((chat.drafts[room.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.plain).foregroundStyle(Ink.accent).help("Send (Return)")
            }
            .disabled(!chat.preview && chat.active == nil)
            .padding(.horizontal, 16).frame(height: 56)
            .background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.edge))
            .padding(6) // grid: ok measured Discord geometry
        }
    }
}


private struct RoomButton: View {
    let room: Channel
    let selected, pinned: Bool
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "number")
                Text(room.title).lineLimit(1)
                Spacer(minLength: 0)
                if pinned { Image(systemName: "star.fill").font(.caption).foregroundStyle(Ink.accent) }
            }
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(selected || hover ? Color.primary : Ink.secondary)
            .padding(.horizontal, 8).frame(height: 32)
            .background(selected ? Ink.selected : hover ? Ink.box : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.onHover { hover = $0 }.help(room.title)
    }
}
