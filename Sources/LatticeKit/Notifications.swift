import Foundation
import MatrixRustSDK

package struct RoomAlert: Sendable {
    package let room: String
    package let event: String
    package let thread: String?
    package let title: String
    package let isDirect: Bool
    package let mention: Bool
    package let noisy: Bool
}

// Only forward fresh events selected by the user's Matrix push rules.
final class Incoming: SyncNotificationListener {
    private let user: String
    private let since = UInt64(Date().timeIntervalSince1970 * 1000)
    private let sink: AsyncStream<RoomAlert>.Continuation

    init(user: String, sink: AsyncStream<RoomAlert>.Continuation) {
        self.user = user
        self.sink = sink
    }

    func onNotification(notification: NotificationItem, roomId: String) {
        guard case let .timeline(event) = notification.event,
              event.senderId() != user, event.timestamp() >= since else { return }
        let room = notification.roomInfo
        sink.yield(RoomAlert(room: roomId, event: event.eventId(), thread: event.threadRootEventId(),
                             title: room.displayName, isDirect: room.isDirect || room.isDm,
                             mention: notification.hasMention == true, noisy: notification.isNoisy == true))
    }

    deinit { sink.finish() }
}

/// Matrix push rules apply to the entire account. Local alert settings may narrow them.
package enum RoomAlerts: String, CaseIterable, Sendable {
    case inherit = "Matrix default"
    case all = "All messages"
    case mentions = "Mentions and keywords"
    case muted = "Mute"
}

package extension Account {
    var mutesFile: URL { path.appending(path: "notification-mutes.json") }

    func roomAlerts(_ room: String) async throws -> RoomAlerts {
        let settings = await client.getNotificationSettings()
        return switch try await settings.getUserDefinedRoomNotificationMode(roomId: room) {
        case nil: .inherit
        case .allMessages: .all
        case .mentionsAndKeywordsOnly: .mentions
        case .mute: .muted
        }
    }

    func setRoomAlerts(_ mode: RoomAlerts, for room: String) async throws {
        let settings = await client.getNotificationSettings()
        let rule: RoomNotificationMode
        switch mode {
        case .inherit:
            return try await settings.restoreDefaultRoomNotificationMode(roomId: room)
        case .all: rule = .allMessages
        case .mentions: rule = .mentionsAndKeywordsOnly
        case .muted: rule = .mute
        }
        try await settings.setRoomNotificationMode(roomId: room, mode: rule)
    }
}
