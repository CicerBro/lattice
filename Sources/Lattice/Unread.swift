import LatticeKit
import SwiftUI

struct UnreadBadge: View {
    let count: UInt64
    var mention = false

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(mention ? Color.white : .primary)
            .padding(.horizontal, 4)
            .frame(minWidth: 20, minHeight: 20)
            .background(mention ? Color(red: 0.81, green: 0.16, blue: 0.24) : Color.primary.opacity(0.14), in: Capsule())
            .fixedSize()
            .accessibilityLabel(mention ? "\(count) mentions" : "\(count) unread")
    }
}

struct SpaceActivity: View {
    let space: Community
    let rooms: [Channel]

    var body: some View {
        let unread = rooms.filter { $0.hasUnread && space.members.contains($0.id) }
        let mentions = unread.reduce(UInt64(0)) { $0 + $1.mentions }
        if mentions > 0 {
            UnreadBadge(count: mentions, mention: true)
                .overlay(Capsule().stroke(Ink.rail, lineWidth: 2))
        } else if !unread.isEmpty {
            Circle().fill(.primary).frame(width: 12, height: 12)
                .overlay(Circle().stroke(Ink.rail, lineWidth: 2)).accessibilityLabel("Unread rooms")
        }
    }
}
