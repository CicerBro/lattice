import LatticeKit
import SwiftUI

struct SpaceLinks: View {
    let chat: Chat
    @Environment(Preferences.self) private var preferences
    var body: some View {
        if let id = chat.spaceID {
            ForEach(chat.graph.parents(of: id)) { parent in
                link(parent, up: true)
            }
            ForEach(chat.graph.children(id)) { child in
                link(child, up: false)
            }
        }
    }

    private func link(_ space: Community, up: Bool) -> some View {
        Button { chat.chooseSpace(space.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: up ? "arrow.turn.up.left" : "square.stack.3d.up.fill")
                    .foregroundStyle(Ink.secondary).frame(width: 20)
                Text(space.title).lineLimit(1)
                Spacer()
                if chat.mutes.deadline(.space(space.id)) != nil {
                    Image(systemName: "bell.slash.fill").font(.caption).accessibilityLabel("Muted")
                }
                if !up {
                    let rooms = chat.graph.rooms(in: space.id)
                    UnreadBadge(activity: chat.activity(for: preferences.alerts) { rooms.contains($0.id) })
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Ink.secondary)
                }
            }
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle())
        }
        .pointerStyle(.link)
        .contextMenu { SidebarMenu(chat: chat, target: .space(space.id)) }
        .help(up ? "Back to \(space.title)" : "Open \(space.title)")
    }
}
