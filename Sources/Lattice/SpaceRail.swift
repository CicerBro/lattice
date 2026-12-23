import SwiftUI
import LatticeKit

struct SpaceRail: View {
    let chat: Chat
    var body: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 8) {
                Button { chat.chooseSpace(nil) } label: {
                    Mark().frame(width: 40, height: 40)
                }.help("All rooms").accessibilityLabel("All rooms")
                    .indicator(chat.spaceID == nil && !chat.pinnedOnly)
                Divider().frame(width: 32).padding(.vertical, 4)
                ForEach(chat.spaces, id: \.id) { space in
                    Button { chat.chooseSpace(space.id) } label: {
                        Text(space.title.prefix(2).uppercased()).font(.headline)
                            .frame(width: 40, height: 40)
                            .background(chat.spaceID == space.id ? Color.indigo : Ink.box,
                                        in: RoundedRectangle(cornerRadius: 12))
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
                }.help("Starred rooms").accessibilityLabel("Starred rooms")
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
