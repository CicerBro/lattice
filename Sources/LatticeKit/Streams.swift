import Foundation
import MatrixRustSDK

// Keep SDK indices intact, including slots for virtual items and hidden state.
private extension TimelineDiff {
    func edit(user: String) -> Edit<Post?> {
        let project = { (item: TimelineItem) in projectPost(item, user: user) }
        return switch self {
        case .append(let values): .append(values.map(project))
        case .reset(let values): .replace(values.map(project))
        case .clear: .replace([])
        case .pushFront(let value): .insert(0, project(value))
        case .pushBack(let value): .append([project(value)])
        case .popFront: .remove(0)
        case .popBack: .pop
        case let .insert(i, value): .insert(Int(i), project(value))
        case let .set(i, value): .set(Int(i), project(value))
        case .remove(let i): .remove(Int(i))
        case .truncate(let n): .trim(Int(n))
        }
    }
}

private extension RoomListEntriesUpdate {
    func edit() async -> Edit<Channel> {
        switch self {
        case .append(let values): .append(await project(values))
        case .reset(let values): .replace(await project(values))
        case .clear: .replace([])
        case .pushFront(let value): .insert(0, await project(value))
        case .pushBack(let value): .append([await project(value)])
        case .popFront: .remove(0)
        case .popBack: .pop
        case let .insert(i, value): .insert(Int(i), await project(value))
        case let .set(i, value): .set(Int(i), await project(value))
        case .remove(let i): .remove(Int(i))
        case .truncate(let n): .trim(Int(n))
        }
    }
}

private func project(_ rooms: [Room]) async -> [Channel] {
    var rows = [Channel]()
    for room in rooms {
        if Task.isCancelled { break }
        rows.append(await project(room))
    }
    return rows
}

private func project(_ room: Room) async -> Channel {
    guard let info = try? await room.roomInfo() else {
        var row = Channel(room.id(), room.displayName() ?? room.rawName() ?? room.id(), room.topic() ?? "", avatar: room.avatarUrl())
        row.invited = room.membership() == .invited
        row.isSpace = room.isSpace()
        return row
    }
    var channel = Channel(info.id, info.displayName ?? info.rawName ?? info.id, info.topic ?? "", avatar: info.avatarUrl)
    channel.invited = info.membership == .invited
    channel.inviter = info.inviter?.userId
    channel.isSpace = info.isSpace
    if let permissions = info.powerLevels {
        channel.canRename = permissions.canOwnUserSendState(stateEvent: .roomName)
        channel.canSetTopic = permissions.canOwnUserSendState(stateEvent: .roomTopic)
        channel.canInvite = permissions.canOwnUserInvite()
    }
    channel.favourite = info.isFavourite
    channel.unread = info.numUnreadMessages
    channel.mentions = info.numUnreadMentions
    channel.markedUnread = info.isMarkedUnread
    return channel
}

private func projectPost(_ item: TimelineItem, user: String) -> Post? {
    if case .readMarker = item.asVirtual() {
        var marker = Post(item.uniqueId().id, "", "", "", .distantPast)
        marker.readMarker = true
        return marker
    }
    guard let event = item.asEvent(), case let .msgLike(content) = event.content else { return nil }
    let body: String
    var missing: String?
    switch content.kind {
    case .message(let message): body = message.body
    case .sticker(let text, _, _): body = text
    case .unableToDecrypt(.megolmV1AesSha2(let id, let cause)):
        switch cause {
        case .sentBeforeWeJoined: body = "Sent before you joined this room."
        case .withheldBySender: body = "The sender withheld this message key."
        case .verificationViolation, .unsignedDevice, .unknownDevice:
            body = "The sender’s device could not be authenticated."
        case .malformed: body = "Invalid encrypted message."
        case .historicalMessageAndBackupIsDisabled:
            body = "No backup was found for this older message."
            missing = id
        case .historicalMessageAndDeviceIsUnverified, .withheldForUnverifiedOrInsecureDevice:
            body = "This device needs verification to request the message key."
            missing = id
        case .unknown:
            body = "Message key unavailable on this device."
            missing = id
        }
    case .unableToDecrypt: body = "Unable to decrypt this message."
    case .redacted: body = "Message removed"
    default: return nil
    }
    var name = event.sender
    if case let .ready(display?, false, _, _, _) = event.senderProfile { name = display }
    var status: String?
    switch event.localSendState {
    case .notSentYet: status = "Sending…"
    case .sendingFailed: status = "Failed to send"
    default: break
    }
    var eventID: String?
    if event.canBeRepliedTo, case .eventId(let id) = event.eventOrTransactionId { eventID = id }
    var post = Post(item.uniqueId().id, event.sender, name, body,
                    Date(timeIntervalSince1970: Double(event.timestamp) / 1000), status: status, eventID: eventID)
    post.missingSession = missing
    if case .eventId(let id) = event.eventOrTransactionId,
       case .message = content.kind { post.receiptID = id }
    if event.isOwn {
        post.readers = event.readReceipts.count - (event.readReceipts[user] == nil ? 0 : 1)
    }
    if case .ready(_, _, let url, _, _) = event.senderProfile { post.avatar = url }
    if case .message(let message) = content.kind {
        if case .text = message.msgType { post.editable = event.isOwn && event.isEditable }
        post.edited = message.isEdited
        post.mentions = message.mentions?.userIds ?? []
        post.attachment = Attachment(message.msgType)
    }
    if let reply = content.inReplyTo {
        var quote = Quote(reply.eventId(), "", "Reply", "Original message unavailable")
        if case let .ready(original, sender, profile, _, _) = reply.event() {
            var title = sender
            if case let .ready(display?, false, _, _, _) = profile { title = display }
            var excerpt = "Original message unavailable"
            if case .msgLike(let details) = original, case .message(let message) = details.kind {
                excerpt = message.body
            }
            quote = Quote(reply.eventId(), sender, title, excerpt)
            if case .ready(_, _, let url, _, _) = profile { quote.avatar = url }
        }
        post.quote = quote
    }
    post.reactions = event.reactions.compactMap { reaction in
        let people = Set(reaction.senders.map(\.senderId))
        return people.isEmpty ? nil : EmojiCount(reaction.key, people.count, mine: people.contains(user))
    }.sorted { $0.key < $1.key }
    return post
}

private final class Events: TimelineListener {
    let sink: AsyncStream<[Edit<Post?>]>.Continuation
    let user: String
    init(_ sink: AsyncStream<[Edit<Post?>]>.Continuation, user: String) {
        self.sink = sink
        self.user = user
    }
    func onUpdate(diff: [TimelineDiff]) { sink.yield(diff.map { $0.edit(user: user) }) }
}

package final class Conversation: Sendable {
    let timeline: Timeline
    package let encrypted: Bool
    package let updates: AsyncStream<[Edit<Post?>]>
    private let handle: TaskHandle

    fileprivate init(_ room: Room, user: String) async throws {
        encrypted = await room.isEncrypted()
        timeline = try await room.timeline()
        let (stream, sink) = AsyncStream<[Edit<Post?>]>.makeStream()
        updates = stream
        handle = await timeline.addListener(listener: Events(sink, user: user))
    }

    deinit { handle.cancel() }

    package func send(_ text: String, replyingTo: String? = nil, mentioning users: [String] = []) async throws {
        var message = messageEventContentFromMarkdown(md: text)
        if !users.isEmpty { message = message.withMentions(mentions: Mentions(userIds: users, room: false)) }
        if let replyingTo {
            _ = try await timeline.sendReply(msg: message, eventId: replyingTo)
        } else {
            _ = try await timeline.send(msg: message)
        }
    }

    package func react(_ event: String, key: String) async throws {
        _ = try await timeline.toggleReaction(itemId: .eventId(eventId: event), key: key)
    }

    package func read(through id: String, share: Bool) async throws {
        try await timeline.sendReadReceipt(receiptType: share ? .read : .readPrivate, eventId: id)
        try await timeline.sendReadReceipt(receiptType: .fullyRead, eventId: id)
    }

    package func retryDecryption(_ posts: [Post]) {
        let sessions = Set(posts.compactMap(\.missingSession))
        if !sessions.isEmpty { timeline.retryDecryption(sessionIds: Array(sessions)) }
    }

    package func older() async throws -> Bool {
        try await timeline.paginateBackwards(numEvents: 40)
    }
}

private extension SpaceFilterUpdate {
    func edit() -> Edit<Community> {
        switch self {
        case .append(let values): .append(values.map(project))
        case .reset(let values): .replace(values.map(project))
        case .clear: .replace([])
        case .pushFront(let value): .insert(0, project(value))
        case .pushBack(let value): .append([project(value)])
        case .popFront: .remove(0)
        case .popBack: .pop
        case let .insert(i, value): .insert(Int(i), project(value))
        case let .set(i, value): .set(Int(i), project(value))
        case .remove(let i): .remove(Int(i))
        case .truncate(let n): .trim(Int(n))
        }
    }
}

package struct Community: Sendable, Identifiable, Equatable {
    package let id, title: String
    package let avatar: String?
    package let members: Set<String>
    package let level: Int

    package init(_ id: String, _ title: String, _ members: Set<String>, avatar: String? = nil, level: Int = 0) {
        self.id = id
        self.title = title
        self.members = members
        self.avatar = avatar
        self.level = level
    }
}

private func project(_ filter: SpaceFilter) -> Community {
    let room = filter.spaceRoom
    return Community(room.roomId, room.displayName, Set(filter.descendants),
                     avatar: room.avatarUrl, level: Int(filter.level))
}

package enum SyncChange: Sendable {
    case spaces([Edit<Community>])
    case list([Edit<Channel>])
    case status(String)
}

private final class Rooms: SpaceServiceSpaceFiltersListener, RoomListEntriesListener, SyncServiceStateObserver {
    let sink: AsyncStream<SyncChange>.Continuation
    let changes: AsyncStream<[RoomListEntriesUpdate]>.Continuation
    init(_ sink: AsyncStream<SyncChange>.Continuation, _ changes: AsyncStream<[RoomListEntriesUpdate]>.Continuation) {
        self.sink = sink
        self.changes = changes
    }
    func onUpdate(filterUpdates: [SpaceFilterUpdate]) {
        sink.yield(.spaces(filterUpdates.map { $0.edit() }))
    }
    func onUpdate(roomEntriesUpdate: [RoomListEntriesUpdate]) {
        changes.yield(roomEntriesUpdate)
    }
    func onUpdate(state: SyncServiceState) {
        switch state {
        case .running: sink.yield(.status("Connected"))
        case .offline: sink.yield(.status("Offline"))
        case .error, .terminated: sink.yield(.status("Sync stopped"))
        case .idle: sink.yield(.status("Connecting"))
        }
    }
}

package final class DirectorySync: Sendable {
    private let service: SyncService
    private let result: RoomListEntriesWithDynamicAdaptersResult
    private let state: TaskHandle
    private let spaces: SpaceService
    private let spaceTask: TaskHandle
    private let projections: Task<Void, Never>
    package let alerts: AsyncStream<RoomAlert>
    package let updates: AsyncStream<SyncChange>

    fileprivate init(_ client: Client) async throws {
        let (stream, sink) = AsyncStream<SyncChange>.makeStream()
        updates = stream
        // Preserve indexed diff order while reading the SDK's async room summaries.
        let (batches, changes) = AsyncStream<[RoomListEntriesUpdate]>.makeStream()
        let listener = Rooms(sink, changes)
        service = try await client.syncService().withOfflineMode().withRoomListTimelineLimit(limit: 1).finish()
        state = service.state(listener: listener)
        let rooms = try await service.roomListService().allRooms()
        result = rooms.entriesWithDynamicAdapters(pageSize: 500, listener: listener)
        _ = result.controller().setFilter(kind: .any(filters: [.invite, .all(filters: [.joined, .nonSpace])]))
        spaces = await client.spaceService()
        spaceTask = await spaces.subscribeToSpaceFilters(listener: listener)
        projections = Task {
            for await batch in batches {
                var edits = [Edit<Channel>]()
                for change in batch {
                    guard !Task.isCancelled else { return }
                    edits.append(await change.edit())
                }
                if !Task.isCancelled { sink.yield(.list(edits)) }
            }
        }
        let (alerts, sender) = AsyncStream<RoomAlert>.makeStream(bufferingPolicy: .bufferingNewest(64))
        self.alerts = alerts
        await client.registerNotificationHandler(listener: Incoming(user: try client.userId(), sink: sender))
        await service.start()
    }

    deinit {
        projections.cancel()
        spaceTask.cancel()
        state.cancel()
        result.entriesStream().cancel()
    }

    package func subscribe(_ id: String) async throws {
        try await service.roomListService().resetAndAddRoomSubscriptions(roomIds: [id])
    }
    package func more() { result.controller().addOnePage() }
    package func start() async { await service.start() }
    package func stop() async { await service.stop() }
}

package extension Account {
    func sync() async throws -> DirectorySync { try await DirectorySync(client) }
    func open(_ id: String) async throws -> Conversation {
        guard let room = try client.getRoom(roomId: id) else { throw Problem.noRoom }
        return try await Conversation(room, user: credentials.user)
    }
}
