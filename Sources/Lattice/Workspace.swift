import SwiftUI
import LatticeKit

struct Workspace: View {
    @Bindable var chat: Chat
    @Environment(Preferences.self) private var preferences
    @Environment(\.openSettings) private var openSettings
    @ViewState private var confirmLogout = false
    @ViewState private var info = false
    @ViewState private var fitsMembers = true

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
                    } else {
                        ContentUnavailableView(chat.scope.emptyTitle, systemImage: chat.scope.symbol,
                                               description: Text(chat.scope.emptyHint))
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).gridProbe("conversation", area: "chat", edge: nil)
            }
        }
        .gridArea("chat", inset: 0)
        .attachmentViewer(chat)
        .task(id: chat.account?.credentials.device) {
            if let account = chat.account { await chat.verification.watch(account) }
        }
        .onChange(of: chat.verification.phase) { _, phase in
            if phase == .finished { chat.active?.retryDecryption(chat.posts) }
        }
        .background(RoomTabShortcuts(chat: chat))
        .sheet(isPresented: $chat.switchingRooms) { RoomSwitcher(chat: chat) }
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
            Button { chat.switchingRooms = true } label: { Image(systemName: "magnifyingglass").frame(width: 32, height: 28) }
                .help("Find a room (⌘K)").accessibilityLabel("Find a room")
            RoomTabStrip(chat: chat, rooms: chat.roomTabs)
            if chat.preview {
                Button("Exit preview") { Task { await chat.exitPreview() } }.foregroundStyle(Ink.accent)
            } else if ["Sync stopped", "Offline"].contains(chat.connection) {
                Button("Reconnect") { chat.reconnect() }
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 92).padding(.trailing, 16)
        .frame(height: 38) // grid: ok measured Discord geometry
        .background(Ink.rail.gesture(WindowDragGesture()))
    }

    var navigation: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SpaceRail(chat: chat)
                    .onChange(of: preferences.hiddenGroups) { _, hidden in
                        if chat.scope != .home, hidden.contains(where: { $0.scope == chat.scope }) {
                            chat.chooseScope(.home)
                        }
                    }
                Divider()
                VStack(spacing: 0) {
                    HStack {
                        let homeHidden = !preferences[shows: .home]
                        if homeHidden && chat.scope != .home {
                            Button { chat.chooseScope(.home) } label: {
                                Image(systemName: "chevron.left").frame(width: 16, height: 24)
                            }
                            .pointerStyle(.link).help("Show all rooms").accessibilityLabel("Show all rooms")
                        }
                        Text(homeHidden && chat.scope == .home ? "All rooms" : chat.space?.title ?? chat.scope.title)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .lineLimit(chat.scope == .outside ? 2 : 1)
                        Spacer()
                        Text("\(chat.filtered.count)").foregroundStyle(Ink.secondary).monospacedDigit()
                    }.padding(.horizontal, 16).frame(height: 49) // grid: ok measured Discord geometry
                    .contentShape(Rectangle())
                    .contextMenu {
                        if let space = chat.space { SidebarMenu(chat: chat, target: .space(space.id)) }
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        TextField("Find a room", text: $chat.filter).textFieldStyle(.plain)
                        if !chat.filter.isEmpty {
                            Button { chat.filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Clear search")
                        } else {
                            Button("⌘K") { chat.switchingRooms = true }
                                .pointerStyle(.link).font(.caption).help("Search all rooms and direct messages")
                        }
                    }.foregroundStyle(Ink.secondary).padding(.horizontal, 8).frame(height: 32)
                        .background(Ink.box, in: RoundedRectangle(cornerRadius: 8)).padding(12)
                    RoomList(chat: chat)
                }.frame(width: 221) // grid: ok measured Discord geometry
            }
            VoiceDock(chat: chat)
            HStack(spacing: 8) {
                Avatar(pictures: chat.pictures, url: chat.profile, title: String(chat.user.dropFirst()), size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(chat.displayName ?? chat.user).help(chat.user).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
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
                        Button("Exit preview") { Task { await chat.exitPreview() } }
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
                Image(systemName: room.channelSymbol).foregroundStyle(Ink.secondary)
                Text(room.title).font(.system(size: 16, weight: .medium, design: .rounded)).lineLimit(1).layoutPriority(1)
                if preferences.showTopics, !room.topic.isEmpty { Text("·  " + room.topic).font(.system(size: 14, design: .rounded)).lineLimit(1).foregroundStyle(Ink.secondary) }
                Spacer(minLength: 0)
                if !room.isVoice {
                    ThreadBrowserButton(chat: chat, room: room)
                    Button { chat.find = chat.find == nil ? RoomFind() : nil } label: {
                        Image(systemName: "magnifyingglass")
                    }.keyboardShortcut("f").help("Find messages (⌘F)").accessibilityLabel("Find messages")
                }
                if chat.active?.encrypted == true {
                    Image(systemName: "lock.fill").foregroundStyle(.green).help("End-to-end encrypted")
                }
                Button {
                    chat.toggleFavourite(room.id)
                } label: {
                    Image(systemName: chat.pinned.contains(room.id) ? "star.fill" : "star")
                }.help(chat.pinned.contains(room.id) ? "Remove from favourites" : "Add to favourites")
                Button { chat.showingMembers.toggle() } label: {
                    Image(systemName: chat.showingMembers ? "person.2.fill" : "person.2")
                        .foregroundStyle(chat.showingMembers ? Ink.accent : .primary)
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .help(chat.showingMembers ? "Hide members (⇧⌘M)" : "Show members (⇧⌘M)")
                .accessibilityLabel(chat.showingMembers ? "Hide members" : "Show members")
                Button { info.toggle() } label: { Image(systemName: "info.circle") }
                    .help("Room details")
                    .sheet(isPresented: $info) { RoomDetails(chat: chat, room: room).id(room.id) }
            }.font(.system(size: 16)).buttonStyle(.plain).padding(.horizontal, 16).frame(height: 49) // grid: ok measured Discord geometry
            Divider()
            HStack(spacing: 0) {
                if room.isVoice {
                    VoicePanel(chat: chat, room: room)
                } else {
                    messages(room)
                }
                if chat.showingMembers && fitsMembers {
                    Divider()
                    MembersPanel(chat: chat)
                }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width >= 760 } action: { fitsMembers = $0 }
            .overlay(alignment: .trailing) {
                if chat.showingMembers && !fitsMembers {
                    HStack(spacing: 0) {
                        Color.black.opacity(0.16).onTapGesture { chat.showingMembers = false }
                        MembersPanel(chat: chat).background(Ink.rail)
                    }
                }
            }
        }
    }

    private func messages(_ room: Channel) -> some View {
        let key = chat.draftKey(room.id)
        return VStack(spacing: 0) {
            if chat.threadRoot != nil { ThreadHeader(chat: chat) }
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
            MessageList(chat: chat, match: chat.find?.current, change: { chat.change = $0 }, unread: chat.threadRoot == nil && room.hasUnread, read: { event in
                chat.read(event, in: room.id, share: preferences.publicReceipts)
            }, download: chat.openAttachment, react: chat.react, pictures: chat.pictures, user: chat.user, reply: { quote in
                chat.replies[key] = quote
            }, posts: chat.posts, jump: chat.jump, loading: chat.loading, end: chat.historyEnd) {
                Task { await chat.older() }
            }
            .overlay {
                if chat.roomError {
                    Ink.canvas.overlay { Button("Retry opening this room") { chat.openSelectedRoom() } }
                } else if !chat.preview && chat.active == nil {
                    Ink.canvas.overlay { ProgressView().controlSize(.small) }
                }
            }
            if let quote = chat.replies[key] {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                    Text("Replying to " + quote.name).fontWeight(.semibold).lineLimit(1)
                    Text(quote.excerpt).foregroundStyle(Ink.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { chat.replies[key] = nil } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).help("Cancel reply").keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 12).frame(height: 32)
                .background(Ink.selected, in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 8)
            }
            if chat.threadRoot == nil { TypingLine(chat: chat) }
            MessageBox(chat: chat, room: room)
        }
    }
}

private struct RoomTabStrip: View {
    let chat: Chat
    let rooms: [Channel]
    @GestureState private var drag: DragGesture.Value?

    var body: some View {
        GeometryReader { area in
            let available = area.size.width / CGFloat(max(1, rooms.count)) - 8
            let width = min(208, max(148, available.rounded(.down)))
            let stride = width + 8
            let move = drag.flatMap { RoomTabDrag($0, stride: stride, count: rooms.count) }
            HStack(spacing: 8) {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(rooms.enumerated(), id: \.element.id) { index, room in
                                let moving = move?.from == index
                                RoomTab(chat: chat, room: room, canClose: rooms.count > 1)
                                    .frame(width: width)
                                    .background(moving ? Ink.selected : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                    .padding(.horizontal, 4)
                                    .zIndex(moving ? 1 : 0)
                                    .offset(x: move?.displacement(of: index) ?? 0) // grid: ok follows the drag
                                    .animation(moving || move == nil ? nil : .snappy(duration: 0.15), value: move?.to)
                            }
                        }
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 5)
                                .updating($drag) { value, state, _ in state = value }
                                .onEnded { value in
                                    guard let drop = RoomTabDrag(value, stride: stride, count: rooms.count) else { return }
                                    chat.moveTab(rooms[drop.from].id, to: rooms[drop.to].id)
                                }
                        )
                    }
                    .frame(maxWidth: stride * CGFloat(rooms.count))
                    .scrollIndicators(.hidden)
                    .onChange(of: chat.selected, initial: true) { _, id in
                        if let id { reader.scrollTo(id) }
                    }
                    .onChange(of: area.size.width) {
                        if let id = chat.selected { reader.scrollTo(id) }
                    }
                }
                if available < width {
                    Menu {
                        ForEach(rooms) { room in
                            Button(room.title, systemImage: chat.selected == room.id ? "checkmark" : room.channelSymbol) {
                                chat.select(room.id)
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.down").frame(width: 28, height: 28)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Show all tabs").accessibilityLabel("Show all tabs")
                }
            }
        }
        .frame(height: 32)
    }
}

private struct RoomTab: View {
    let chat: Chat
    @Environment(Preferences.self) private var preferences
    let room: Channel
    let canClose: Bool
    @ViewState private var hovering = false

    var body: some View {
        let selected = chat.selected == room.id
        HStack(spacing: 0) {
            Button { chat.select(room.id) } label: {
                HStack(spacing: 8) {
                    Image(systemName: room.channelSymbol)
                    Text(room.title).lineLimit(1)
                    Spacer(minLength: 0)
                    if !selected {
                        UnreadBadge(activity: chat.activity(for: room, mode: preferences.alerts), compact: true)
                    }
                }
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .padding(.leading, 12).frame(height: 32)
                .contentShape(Rectangle())
            }
            if canClose {
                Button { chat.closeTab(room.id) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                        .foregroundStyle(hovering ? Color.primary : Ink.secondary)
                }
                .accessibilityLabel("Close \(room.title) tab")
                .help("Close Tab")
            }
        }
        .foregroundStyle(selected ? Color.primary : Ink.secondary)
        .background(selected ? Ink.box : hovering ? Ink.selected : Color.clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .pointerStyle(.link)
        .contextMenu { SidebarMenu(chat: chat, target: .room(room.id)) }
    }
}

// Handle the shortcut before the composer or macOS Close Window command consumes it.
private struct RoomTabShortcuts: NSViewRepresentable {
    let chat: Chat

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var monitor: Any? }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak view, weak chat] event in
            guard let window = view?.window, event.window === window, window.attachedSheet == nil,
                  event.charactersIgnoringModifiers?.lowercased() == "w" else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            guard modifiers == .control || modifiers == .command,
                  let chat, !chat.busy, let id = chat.selected else { return event }
            return chat.closeTab(id) ? nil : event
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }
}
