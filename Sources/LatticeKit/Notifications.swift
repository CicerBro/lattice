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
    private let preview: String?

    fileprivate init(_ event: TimelineEvent, room: String, notification: NotificationItem, includePreview: Bool) {
        let info = notification.roomInfo
        self.room = room
        self.event = event.eventId()
        thread = event.threadRootEventId()
        title = info.displayName
        isDirect = info.isDirect || info.isDm
        mention = notification.hasMention == true
        noisy = notification.isNoisy == true
        let text = includePreview ? Self.previewText(event) : nil
        if !isDirect, let text {
            let sender = notification.senderInfo
            preview = Self.roomPreview(text, userID: event.senderId(), displayName: sender.displayName,
                                       ambiguous: sender.isNameAmbiguous)
        } else {
            preview = text
        }
    }

    package func body(showPreview: Bool) -> String {
        if showPreview, let preview { return preview }
        return mention ? "You were mentioned" : "New message"
    }

    package static func roomPreview(_ text: String, userID: String, displayName: String?, ambiguous: Bool) -> String {
        let name = displayName?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        let sender = ambiguous || name.isEmpty ? userID : name
        let label = sender.count > 48 ? String(sender.prefix(47)) + "…" : sender
        return "\(label): \(text)"
    }

    private static func previewText(_ event: TimelineEvent) -> String? {
        guard case let .messageLike(.roomMessage(message, reply)) = try? event.content() else { return nil }
        let body: String?
        switch message {
        case .text(let value): body = value.body
        case .notice(let value): body = value.body
        case .emote(let value): body = value.body
        case .image(let value): body = value.caption
        case .video(let value): body = value.caption
        case .audio(let value): body = value.caption
        case .file(let value): body = value.caption
        case .gallery(let value): body = value.body
        default: return nil
        }
        guard let body else { return nil }
        var text = body[...]
        // Older Matrix clients prepend the quoted message to the plain-text reply.
        if reply != nil, text.hasPrefix("> "), let end = text.range(of: "\n\n") {
            text = text[end.upperBound...]
        }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return nil }
        return line.count > 240 ? String(line.prefix(239)) + "…" : line
    }
}

// Only forward fresh events selected by the user's Matrix push rules.
final class Incoming: SyncNotificationListener {
    private let user: String
    private let since = UInt64(Date().timeIntervalSince1970 * 1000)
    private let sink: AsyncStream<RoomAlert>.Continuation
    private let includePreviews: @Sendable () -> Bool

    init(user: String, sink: AsyncStream<RoomAlert>.Continuation, includePreviews: @escaping @Sendable () -> Bool) {
        self.user = user
        self.sink = sink
        self.includePreviews = includePreviews
    }

    func onNotification(notification: NotificationItem, roomId: String) {
        guard case let .timeline(event) = notification.event,
              event.senderId() != user, event.timestamp() >= since else { return }
        sink.yield(RoomAlert(event, room: roomId, notification: notification, includePreview: includePreviews()))
    }

    deinit { sink.finish() }
}

/// Matrix push rules apply to the entire account. Local alert settings may narrow them.
package enum RoomAlerts: String, CaseIterable, Sendable {
    case inherit = "Matrix default"
    case all = "All messages"
    case mentions = "Mentions and keywords"
    case muted = "Mute"

    init(_ mode: RoomNotificationMode?) {
        self = switch mode {
        case nil: .inherit
        case .allMessages: .all
        case .mentionsAndKeywordsOnly: .mentions
        case .mute: .muted
        }
    }
}

package extension Account {
    var mutesFile: URL { path.appending(path: "notification-mutes.json") }

    func roomAlerts(_ room: String) async throws -> RoomAlerts {
        let settings = await client.getNotificationSettings()
        return RoomAlerts(try await settings.getUserDefinedRoomNotificationMode(roomId: room))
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
