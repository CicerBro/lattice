import LatticeKit
import SwiftUI

struct UnreadActivity: Equatable {
    var hasUnread = false
    var count: UInt64 = 0
}

extension Chat {
    func isMuted(_ room: Channel) -> Bool {
        room.alerts == .muted || mutes.contains(room.id)
    }

    func activity(for room: Channel, mode: AlertMode) -> UnreadActivity {
        guard room.hasUnread, !isMuted(room) else { return UnreadActivity() }
        guard mode != .off else { return UnreadActivity(hasUnread: true) }
        // Matrix already includes mentions in the notification count. Ordinary
        // room messages stay gray even when they can trigger a banner.
        let countDMs = room.isDirect && mode.includesMessages(isDirect: true) && room.alerts != .mentions
        return UnreadActivity(hasUnread: true, count: countDMs ? room.unreadNotifications : room.mentions)
    }

    func activity(for mode: AlertMode, in subset: [Channel]? = nil,
                  including includes: (Channel) -> Bool = { _ in true }) -> UnreadActivity {
        var result = UnreadActivity()
        for room in subset ?? rooms where room.hasUnread && includes(room) {
            let item = activity(for: room, mode: mode)
            result.hasUnread = result.hasUnread || item.hasUnread
            result.count += item.count
        }
        return result
    }
}

private let badgeRed = Color(red: 0.81, green: 0.16, blue: 0.24)

struct CountBadge: View {
    let count: UInt64

    var body: some View {
        Text(count > 99 ? "99+" : String(count))
            .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .frame(minWidth: 20, minHeight: 20)
            .background(badgeRed, in: Capsule())
            .fixedSize()
    }
}

struct UnreadBadge: View {
    let activity: UnreadActivity
    var compact = false
    var outlined = false

    var body: some View {
        if activity.hasUnread {
            Group {
                if activity.count > 0 && !compact {
                    CountBadge(count: activity.count)
                } else {
                    Circle().fill(activity.count > 0 ? badgeRed : Ink.inactiveRoom)
                        .frame(width: outlined ? 12 : 8, height: outlined ? 12 : 8)
                        .frame(minWidth: compact || outlined ? nil : 20)
                }
            }
            .overlay {
                if outlined { Capsule().stroke(Ink.rail, lineWidth: 2) }
            }
            .accessibilityLabel(activity.count > 0 ? "\(activity.count) unread DMs or mentions" : "Unread")
            .allowsHitTesting(false)
        }
    }
}
