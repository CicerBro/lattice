import SwiftUI
import LatticeKit

extension Channel {
    var channelSymbol: String { isVoice ? "speaker.wave.2.fill" : isDirect ? "person.fill" : "number" }
}

extension NSEvent {
    static var opensRoomInNewTab: Bool {
        guard let event = NSApp.currentEvent, event.type == .leftMouseUp || event.type == .leftMouseDown else { return false }
        return !event.modifierFlags.intersection([.command, .shift]).isEmpty
    }
}

struct RoomList: View {
    let chat: Chat
    @Environment(Preferences.self) private var preferences
    @ViewState private var count = 500

    var body: some View {
        let rooms = chat.filtered
        let direct = rooms.filter { $0.isDirect && !$0.isVoice }
        let voice = rooms.filter(\.isVoice)
        let regular = rooms.filter { !$0.isDirect && !$0.isVoice }
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    SpaceLinks(chat: chat)
                    if !direct.isEmpty || ((chat.scope == .home || chat.scope == .people) && chat.filter.isEmpty) {
                        HStack(spacing: 4) {
                            heading("Direct messages")
                            Spacer()
                            Button { chat.hub = .direct } label: {
                                Image(systemName: "plus").frame(width: 24, height: 24)
                            }.foregroundStyle(Ink.secondary).pointerStyle(.link)
                                .help("New direct message").accessibilityLabel("New direct message")
                        }
                        rows(direct, section: "direct")
                    }
                    if !regular.isEmpty {
                        heading("Rooms")
                        rows(regular, section: "channels") // Preserve existing folder scopes.
                    }
                    if !voice.isEmpty || (chat.space != nil && chat.filter.isEmpty) {
                        HStack(spacing: 4) {
                            heading("Voice rooms")
                            Spacer()
                            if let space = chat.space { CreateVoiceRoomButton(chat: chat, space: space) }
                        }
                        rows(voice, section: "voice")
                    }
                    if rooms.isEmpty {
                        Text(chat.filter.isEmpty ? chat.scope.emptyTitle : "No matching rooms")
                            .foregroundStyle(Ink.secondary).padding(8)
                    }
                    if chat.rooms.count >= count {
                        Button("More rooms") { chat.directory?.more(); count += 500 }.padding(8)
                    }
                }.padding(.horizontal, 8)
            }.onChange(of: chat.selected) { _, selected in
                if let selected { reader.scrollTo(selected) }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 14, weight: .regular, design: .rounded))
            .foregroundStyle(Ink.inactiveRoom).padding(.vertical, 8).padding(.leading, 8)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func rows(_ rooms: [Channel], section: String) -> some View {
        if chat.filter.isEmpty && chat.scope.usesFolders {
            let scope = section + "/" + (chat.spaceID ?? "")
            let groups = chat.folders.groups(rooms, in: scope)
            ForEach(groups) { group in
                if let folder = group.folder {
                    VStack(alignment: .leading, spacing: 0) {
                        Button { chat.folders.toggle(folder.id) } label: {
                            HStack(spacing: 8) {
                                Image(systemName: folder.expanded ? "chevron.down" : "chevron.right")
                                    .font(.caption).frame(width: 12)
                                Image(systemName: "folder.fill").foregroundStyle(Ink.accent)
                                Text(folder.title).lineLimit(1)
                                Spacer(minLength: 0)
                                if !folder.expanded {
                                    UnreadBadge(activity: chat.activity(for: preferences.alerts, in: group.items))
                                }
                            }
                            .padding(.horizontal, 8).frame(height: 32)
                            .background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .pointerStyle(.link).accessibilityValue(folder.expanded ? "Expanded" : "Collapsed")
                        .folderHeader(chat, folder: folder)
                        if folder.expanded {
                            ForEach(group.items) { room in
                                button(room).folderItem(chat, scope: scope, item: room.id, grouped: true)
                                    .padding(.leading, 12).id(room.id)
                            }
                        }
                    }
                } else {
                    let room = group.items[0]
                    button(room).folderItem(chat, scope: scope, item: room.id, grouped: false)
                }
            }.environment(\.sidebarOrder, groups.map(\.id))
        } else {
            ForEach(rooms) { room in
                button(room).padding(.vertical, 1)
                    .contextMenu { SidebarMenu(chat: chat, target: .room(room.id)) }
            }
        }
    }

    private func button(_ room: Channel) -> some View {
        RoomButton(pictures: chat.pictures, room: room, selected: room.id == chat.selected,
                   pinned: chat.pinned.contains(room.id), muted: chat.isMuted(room),
                   activity: chat.activity(for: room, mode: preferences.alerts)) {
            chat.select(room.id, inNewTab: NSEvent.opensRoomInNewTab)
        }
    }
}

private struct RoomButton: View {
    @Environment(Preferences.self) private var preferences
    let pictures: Pictures
    let room: Channel
    let selected, pinned, muted: Bool
    let activity: UnreadActivity
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if preferences.showRoomAvatars, let url = room.avatar {
                    Avatar(pictures: pictures, url: url, title: room.title, size: 20)
                        .overlay(alignment: .bottomTrailing) {
                            if muted {
                                Image(systemName: "bell.slash.fill").font(.caption2)
                                    .background(Ink.canvas, in: Circle()).accessibilityLabel("Muted")
                            }
                        }
                } else if muted {
                    Image(systemName: "bell.slash.fill").font(.callout).accessibilityLabel("Muted")
                } else { Image(systemName: room.channelSymbol) }
                Text(room.title).lineLimit(1)
                Spacer(minLength: 0)
                if pinned { Image(systemName: "star.fill").font(.caption).foregroundStyle(Ink.accent) }
                UnreadBadge(activity: activity)
            }
            .font(.system(size: 16, weight: activity.hasUnread ? .semibold : selected ? .medium : .regular, design: .rounded))
            .foregroundStyle(selected || hover || activity.hasUnread ? Color.primary : Ink.inactiveRoom)
            .padding(.horizontal, 8).frame(height: 32)
            .background(selected ? Ink.selected : hover ? Ink.box : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.pointerStyle(.link).onHover { hover = $0 }
            .help(room.hasUnread ? "\(room.title) · \(room.unread) unread · \(room.mentions) mentions" : room.title)
    }
}
