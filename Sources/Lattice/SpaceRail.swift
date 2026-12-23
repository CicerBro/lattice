import SwiftUI
import LatticeKit

struct SpaceRail: View {
    let chat: Chat
    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 8) {
                Button { chat.chooseSpace(nil) } label: {
                    Mark().frame(width: 40, height: 40)
                }.pointerStyle(.link).help("All rooms").accessibilityLabel("All rooms")
                    .indicator(chat.spaceID == nil && !chat.pinnedOnly)
                Divider().frame(width: 32).padding(.vertical, 4)
                ForEach(chat.graph.roots, id: \.id) { space in
                    Button { chat.chooseSpace(space.id) } label: {
                        Avatar(pictures: chat.pictures, url: chat.preview ? space.id : space.avatar,
                               title: space.title, size: 40, round: false)
                    }
                    .pointerStyle(.link)
                    .overlay(alignment: .bottomTrailing) {
                        SpaceActivity(members: chat.graph.rooms(in: space.id), rooms: chat.rooms).allowsHitTesting(false)
                    }
                    .indicator(chat.spaceID == space.id)
                    .help(space.title).accessibilityLabel(space.title)
                    .accessibilityAddTraits(chat.spaceID == space.id ? .isSelected : [])
                }
                Divider().frame(width: 32).padding(.vertical, 4)
                Button {
                    let starred = !chat.pinnedOnly
                    chat.chooseSpace(nil)
                    chat.pinnedOnly = starred
                    if starred, let room = chat.filtered.first { chat.select(room.id) }
                } label: {
                    Image(systemName: chat.pinnedOnly ? "star.fill" : "star")
                        .font(.system(size: 18)).foregroundStyle(chat.pinnedOnly ? Ink.accent : .primary)
                        .frame(width: 40, height: 40)
                        .background(Ink.box, in: RoundedRectangle(cornerRadius: 12))
                }.pointerStyle(.link).help("Starred rooms").accessibilityLabel("Starred rooms")
                Button { chat.hub = chat.invitations.isEmpty ? .direct : .invites } label: {
                    Image(systemName: "plus").font(.title2).foregroundStyle(Ink.accent)
                        .frame(width: 40, height: 40)
                        .background(Ink.box, in: RoundedRectangle(cornerRadius: 12))
                }
                .overlay(alignment: .bottomTrailing) {
                    if !chat.invitations.isEmpty {
                        UnreadBadge(count: UInt64(chat.invitations.count), mention: true)
                            .accessibilityLabel("Pending invitations").allowsHitTesting(false)
                    }
                }
                .pointerStyle(.link).help("Rooms and invitations (⌘N)")
                .keyboardShortcut("n").accessibilityLabel("Rooms and invitations")
            }.padding(.vertical, 8)
        }.scrollIndicators(.hidden).frame(width: 68)
    }
}

private extension View {
    func indicator(_ active: Bool) -> some View {
        frame(width: 68).overlay(alignment: .leading) {
            if active { Capsule().fill(.primary).frame(width: 4, height: 32) }
        }
    }
}
