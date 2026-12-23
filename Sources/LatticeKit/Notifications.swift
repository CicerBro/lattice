import Foundation
import MatrixRustSDK

package struct RoomAlert: Sendable {
    package let room: String
    package let event: String
    package let title: String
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
        sink.yield(RoomAlert(room: roomId, event: event.eventId(), title: notification.roomInfo.displayName,
                             mention: notification.hasMention == true, noisy: notification.isNoisy == true))
    }

    deinit { sink.finish() }
}
