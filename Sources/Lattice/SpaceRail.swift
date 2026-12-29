import SwiftUI
import LatticeKit

struct SpaceRail: View {
    let chat: Chat
    @Environment(Preferences.self) private var preferences
    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 8) {
                let visible = preferences.visibleGroups
                if !visible.isEmpty {
                    VStack(spacing: 4) {
                        ForEach(visible, id: \.self) { group in
                            groupButton(group)
                        }
                    }
                    Divider().frame(width: 32).padding(.vertical, 4)
                }
                Button { chat.hub = .spaces } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "square.stack.3d.up").font(.system(size: 18))
                        Text("Spaces").font(.caption.weight(.medium))
                    }
                    .frame(width: 56, height: 48).contentShape(Rectangle())
                }
                .pointerStyle(.link).help("View joined Spaces and find more").accessibilityLabel("Spaces")
                let groups = chat.folders.groups(chat.graph.roots, in: "spaces")
                VStack(spacing: 0) {
                    ForEach(groups) { group in
                        if let folder = group.folder {
                            spaceFolder(folder, spaces: group.items)
                        } else {
                            spaceButton(group.items[0], grouped: false)
                        }
                    }
                }.environment(\.sidebarOrder, groups.map(\.id))
                Divider().frame(width: 32).padding(.vertical, 4)
                Button { chat.hub = chat.invitations.isEmpty ? .direct : .invites } label: {
                    Image(systemName: "plus").font(.title2).foregroundStyle(Ink.accent)
                        .frame(width: 40, height: 40)
                        .background(Ink.box, in: RoundedRectangle(cornerRadius: 12))
                }
                .overlay(alignment: .bottomTrailing) {
                    if !chat.invitations.isEmpty {
                        CountBadge(count: UInt64(chat.invitations.count))
                            .accessibilityLabel("Pending invitations").allowsHitTesting(false)
                    }
                }
                .pointerStyle(.link).help("Rooms and Spaces (⌘N)")
                .keyboardShortcut("n").accessibilityLabel("Rooms and Spaces")
            }.padding(.vertical, 8)
        }.scrollIndicators(.hidden).frame(width: 68)
    }

    private func groupButton(_ group: SidebarGroup) -> some View {
        let scope = group.scope
        let active = chat.scope == scope
        return Button { chat.chooseScope(scope) } label: {
            VStack(spacing: 4) {
                Image(systemName: scope.symbol).font(.system(size: 18)).frame(height: 20)
                Text(group.label)
                    .font(.system(size: 11, weight: .medium, design: .rounded)).lineLimit(1)
            }
            .foregroundStyle(active ? Ink.accent : Ink.secondary)
            .frame(width: 60, height: 48)
            .background(active ? Ink.selected : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .topTrailing) {
                let activity = chat.activity(for: preferences.alerts) { chat.includes($0, in: scope) }
                UnreadBadge(activity: activity, compact: true).padding(4)
            }
            .contentShape(Rectangle())
        }
        .pointerStyle(.link)
        .indicator(active)
        .help(scope.title)
        .accessibilityLabel(scope.title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func avatar(_ space: Community, size: CGFloat) -> some View {
        Avatar(pictures: chat.pictures, url: chat.preview ? space.id : space.avatar,
               title: space.title, size: size, round: size < 40)
    }

    private func spaceButton(_ space: Community, grouped: Bool) -> some View {
        Button { chat.chooseSpace(space.id) } label: { avatar(space, size: 40) }
            .pointerStyle(.link)
            .overlay(alignment: .topTrailing) {
                if chat.mutes.deadline(.space(space.id)) != nil {
                    Image(systemName: "bell.slash.fill").font(.caption2)
                        .frame(width: 16, height: 16).background(Ink.rail, in: Circle())
                        .accessibilityLabel("Muted").allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                let rooms = chat.graph.rooms(in: space.id)
                UnreadBadge(activity: chat.activity(for: preferences.alerts) { rooms.contains($0.id) }, outlined: true)
            }
            .folderItem(chat, scope: "spaces", item: space.id, grouped: grouped)
            .indicator(chat.spaceID == space.id)
            .help(space.title).accessibilityLabel(space.title)
            .accessibilityAddTraits(chat.spaceID == space.id ? .isSelected : [])
    }

    private func spaceFolder(_ folder: SidebarFolder, spaces: [Community]) -> some View {
        let active = spaces.contains { $0.id == chat.spaceID }
        return VStack(spacing: 0) {
            Button { chat.folders.toggle(folder.id) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(folder.expanded ? Ink.selected : Ink.box)
                    if folder.expanded {
                        Image(systemName: "folder.fill").font(.system(size: 16)).foregroundStyle(Ink.accent)
                    } else {
                        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                            ForEach(0..<(spaces.count > 2 ? 2 : 1), id: \.self) { row in
                                GridRow {
                                    ForEach(0..<2, id: \.self) { col in
                                        let index = row * 2 + col
                                        if index < spaces.count { avatar(spaces[index], size: 16) }
                                        else { Color.clear.frame(width: 16, height: 16) }
                                    }
                                }
                            }
                        }
                    }
                }.frame(width: 40, height: 40).contentShape(Rectangle())
            }
            .pointerStyle(.link)
            .accessibilityLabel(folder.title).accessibilityValue(folder.expanded ? "Expanded" : "Collapsed")
            .help(folder.title + "\n" + spaces.map(\.title).joined(separator: ", "))
            .overlay(alignment: .bottomTrailing) {
                if !folder.expanded {
                    let rooms = spaces.reduce(into: Set<String>()) { $0.formUnion(chat.graph.rooms(in: $1.id)) }
                    UnreadBadge(activity: chat.activity(for: preferences.alerts) { rooms.contains($0.id) }, outlined: true)
                }
            }
            .folderHeader(chat, folder: folder)
            .indicator(!folder.expanded && active)
            if folder.expanded {
                ForEach(spaces) { space in spaceButton(space, grouped: true) }
            }
        }
        .background {
            if folder.expanded { RoundedRectangle(cornerRadius: 16).fill(Ink.box).frame(width: 48) }
        }
    }
}

private extension View {
    func indicator(_ active: Bool) -> some View {
        frame(width: 68).overlay(alignment: .leading) {
            if active { Capsule().fill(.primary).frame(width: 4, height: 32) }
        }
    }
}
