import Foundation
import MatrixRustSDK

package struct Person: Identifiable, Equatable, Sendable {
    package let id, name: String
    package let avatar: String?

    package init(_ id: String, _ name: String?, avatar: String?) {
        self.id = id
        self.name = name.flatMap { $0.isEmpty ? nil : $0 } ?? id
        self.avatar = avatar
    }
}

package enum Presence: Sendable {
    case online, away, recentlyActive, offline

    // Synapse also returns just {"presence":"offline"} when presence is disabled.
    // A client using Sliding Sync can have recent activity without publishing Online.
    package static func offlineReport(lastActiveAgoMs: UInt64?, currentlyActive: Bool?, status: String?) -> Presence? {
        if currentlyActive == true || (lastActiveAgoMs.map { $0 < 5 * 60 * 1000 } ?? false) {
            return .recentlyActive
        }
        guard lastActiveAgoMs != nil || currentlyActive != nil || status?.isEmpty == false else { return nil }
        return .offline
    }
}

// Preserve only the latest snapshot. Cancelling the consumer tears down the
// SDK subscription even when the room has no further activity.
private final class MemberChanges: RoomMembersUpdatesListener {
    let sink: AsyncStream<Void>.Continuation
    init(_ sink: AsyncStream<Void>.Continuation) { self.sink = sink }
    func onUpdate() { sink.yield(()) }
}

private final class Typists: TypingNotificationsListener {
    let sink: AsyncStream<[String]>.Continuation
    let user: String
    init(_ sink: AsyncStream<[String]>.Continuation, user: String) {
        self.sink = sink
        self.user = user
    }
    func call(typingUserIds: [String]) { sink.yield(typingUserIds.filter { $0 != user }) }
}

package extension Account {
    func typingUpdates(in id: String) throws -> AsyncStream<[String]> {
        let target = try room(id)
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { sink in
            let watcher = target.subscribeToTypingNotifications(listener: Typists(sink, user: credentials.user))
            sink.onTermination = { _ in watcher.cancel() }
        }
    }

    func setTyping(_ active: Bool, in id: String) async throws {
        try await room(id).typingNotice(isTyping: active)
    }

    func memberChanges(in id: String) throws -> AsyncStream<Void> {
        let target = try room(id)
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { sink in
            let watcher = target.subscribeToMembersUpdates(listener: MemberChanges(sink))
            sink.onTermination = { _ in watcher.cancel() }
            sink.yield(())
        }
    }

    // Only the first request can trigger a full membership sync. Notifications
    // from the SDK are invalidations of its already updated local store.
    func members(in id: String, sync: Bool = true) async throws -> [Person] {
        let target = try room(id)
        let iterator = try await sync ? target.members() : target.membersNoSync()
        var people = [Person]()
        while let chunk = iterator.nextChunk(chunkSize: 256), !chunk.isEmpty {
            try Task.checkCancellation()
            for user in chunk where user.membership == .join && !user.isServiceMember {
                people.append(Person(user.userId, user.displayName, avatar: user.avatarUrl))
            }
        }
        people.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return people
    }

    func presence(of user: String) async throws -> Presence? {
        let info = try await client.fetchPresence(userId: user)
        return switch info.presence {
        case .online: .online
        case .offline: Presence.offlineReport(lastActiveAgoMs: info.lastActiveAgoMs,
                                              currentlyActive: info.currentlyActive, status: info.statusMsg)
        case .unavailable: .away
        }
    }
}
