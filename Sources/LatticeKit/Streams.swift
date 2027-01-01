import Foundation
import MatrixRustSDK

// Keep SDK indices intact, including slots for virtual items and hidden state.
private extension TimelineDiff {
    func edit(user: String) -> Edit<TimelineSlot> {
        let project = { (item: TimelineItem) in projectSlot(item, user: user) }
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

private struct RoomProjection {
    // Room type is immutable. Cache only known values for this sync, since
    // invitations and partial state can arrive before m.room.create.
    private var voice = [String: Bool]()

    private mutating func isVoice(_ room: Room) async -> Bool {
        let id = room.id()
        if let value = voice[id] { return value }
        guard let value = await room.voiceChannelType() else { return false }
        if voice.count >= 4096 { voice.removeAll(keepingCapacity: true) }
        voice[id] = value
        return value
    }

    mutating func edit(_ change: RoomListEntriesUpdate) async -> Edit<Channel> {
        switch change {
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

    private mutating func project(_ rooms: [Room]) async -> [Channel] {
        var rows = [Channel]()
        for room in rooms {
            if Task.isCancelled { break }
            rows.append(await project(room))
        }
        return rows
    }

    private mutating func project(_ room: Room) async -> Channel {
        guard let info = try? await room.roomInfo() else {
            var row = Channel(room.id(), room.displayName() ?? room.rawName() ?? room.id(), room.topic() ?? "", avatar: room.avatarUrl())
            row.invited = room.membership() == .invited
            row.isSpace = room.isSpace()
            row.isVoice = await isVoice(room)
            row.isDirect = await room.isDirect()
            return row
        }
        var channel = Channel(info.id, info.displayName ?? info.rawName ?? info.id, info.topic ?? "", avatar: info.avatarUrl)
        channel.invited = info.membership == .invited
        channel.inviter = info.inviter?.userId
        channel.isSpace = info.isSpace
        channel.isVoice = await isVoice(room)
        channel.isDirect = info.isDirect || info.isDm
        if let permissions = info.powerLevels {
            channel.canRename = permissions.canOwnUserSendState(stateEvent: .roomName)
            channel.canSetTopic = permissions.canOwnUserSendState(stateEvent: .roomTopic)
            channel.canInvite = permissions.canOwnUserInvite()
        }
        channel.favourite = info.isFavourite
        channel.unread = info.numUnreadMessages
        channel.unreadNotifications = info.numUnreadNotifications
        channel.mentions = info.numUnreadMentions
        channel.alerts = RoomAlerts(info.cachedUserDefinedNotificationMode)
        channel.markedUnread = info.isMarkedUnread
        return channel
    }
}

private func projectSlot(_ item: TimelineItem, user: String) -> TimelineSlot {
    if case .readMarker = item.asVirtual() {
        var marker = Post(item.uniqueId().id, "", "", "", .distantPast)
        marker.readMarker = true
        return TimelineSlot(marker)
    }
    guard let event = item.asEvent() else { return TimelineSlot(nil) }
    let receipts = event.readReceipts.compactMap { id, receipt -> MessageReader? in
        guard id != user else { return nil }
        return MessageReader(id, date: receipt.timestamp.map { Date(timeIntervalSince1970: Double($0) / 1000) })
    }
    return TimelineSlot(projectPost(item, event: event, user: user), receipts: receipts)
}

private func projectPost(_ item: TimelineItem, event: EventTimelineItem, user: String) -> Post? {
    guard case let .msgLike(content) = event.content else { return nil }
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
                    Date(timeIntervalSince1970: Double(event.timestamp) / 1000), status: status, eventID: eventID,
                    previewMarkdown: false)
    post.missingSession = missing
    if event.isOwn, case .transactionId(let id) = event.eventOrTransactionId {
        post.pendingTransactionID = id
        if case .sendingFailed(_, let recoverable) = event.localSendState {
            post.failureIsRecoverable = recoverable
        }
    }
    post.threadRoot = content.threadRoot
    post.threadCount = Int(clamping: content.threadSummary?.numReplies() ?? 0)
    if case .eventId(let id) = event.eventOrTransactionId,
       case .message = content.kind { post.receiptID = id }
    if case .ready(_, _, let url, _, _) = event.senderProfile { post.avatar = url }
    if case .message(let message) = content.kind {
        if case .text = message.msgType { post.editable = event.isOwn && event.isEditable }
        post.edited = message.isEdited
        post.formatting = MessageFormatting.matrix(body, html: message.msgType.formattedHTML)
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
        let senders = Dictionary(reaction.senders.map {
            ($0.senderId, Date(timeIntervalSince1970: Double($0.timestamp) / 1000))
        }, uniquingKeysWith: max)
        return senders.isEmpty ? nil : EmojiCount(reaction.key, senders: senders, user: user)
    }.sorted { $0.key < $1.key }
    return post
}

private final class Events: TimelineListener {
    let sink: AsyncStream<[Edit<TimelineSlot>]>.Continuation
    let user: String
    init(_ sink: AsyncStream<[Edit<TimelineSlot>]>.Continuation, user: String) {
        self.sink = sink
        self.user = user
    }
    func onUpdate(diff: [TimelineDiff]) { sink.yield(diff.map { $0.edit(user: user) }) }
}

package final class Conversation: Sendable {
    let timeline: Timeline
    package let threadRoot: String?
    package let initiallyAtStart: Bool
    package let encrypted: Bool
    package let updates: AsyncStream<[Edit<TimelineSlot>]>
    private let handle: TaskHandle

    fileprivate init(_ room: Room, user: String, threadRoot: String?) async throws {
        encrypted = await room.isEncrypted()
        self.threadRoot = threadRoot
        let focus = threadRoot.map { TimelineFocus.thread(rootEventId: $0) } ?? .live(hideThreadedEvents: true)
        timeline = try await room.timelineWithConfiguration(configuration: TimelineConfiguration(
            focus: focus, filter: .all, internalIdPrefix: nil, dateDividerMode: .daily,
            trackReadReceipts: .allEvents, reportUtds: false))
        // A newly focused thread can start empty, even when the root is cached
        // on the main timeline. Fetch the first page before enabling replies.
        initiallyAtStart = threadRoot == nil ? false : try await timeline.paginateBackwards(numEvents: 40)
        let (stream, sink) = AsyncStream<[Edit<TimelineSlot>]>.makeStream()
        updates = stream
        handle = await timeline.addListener(listener: Events(sink, user: user))
    }

    deinit { handle.cancel() }

    package func send(_ text: String, replyingTo: String? = nil, mentioning users: [String] = []) async throws {
        let message = messageContent(text, mentioning: users)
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
        guard threadRoot == nil else { return }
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

package enum SyncChange: Sendable {
    case spaces([Edit<Community>])
    case list([Edit<Channel>])
    case status(String)
}

private final class Rooms: RoomListEntriesListener, SyncServiceStateObserver {
    let sink: AsyncStream<SyncChange>.Continuation
    let changes: AsyncStream<[RoomListEntriesUpdate]>.Continuation
    init(_ sink: AsyncStream<SyncChange>.Continuation, _ changes: AsyncStream<[RoomListEntriesUpdate]>.Continuation) {
        self.sink = sink
        self.changes = changes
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
    private let spaceRefresh: Task<Void, Never>
    private let spaceTask: TaskHandle
    private let joinedSpacesTask: TaskHandle
    private let spaceSignal: AsyncStream<Void>.Continuation
    private let projections: Task<Void, Never>
    package let alerts: AsyncStream<RoomAlert>
    package let updates: AsyncStream<SyncChange>

    fileprivate init(_ client: Client, includePreviews: @escaping @Sendable () -> Bool) async throws {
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
        let (refresh, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        spaceSignal = signal
        let observer = SpaceObserver(signal)
        spaceTask = await spaces.subscribeToSpaceFilters(listener: observer)
        joinedSpacesTask = await spaces.subscribeToTopLevelJoinedSpaces(listener: observer)
        spaceRefresh = Task {
            var previous: [Community]?
            for await _ in refresh {
                let snapshot = await SpaceObserver.joined(client)
                guard !Task.isCancelled else { return }
                if snapshot != previous {
                    sink.yield(.spaces([.replace(snapshot)]))
                    previous = snapshot
                }
            }
        }
        signal.yield(())
        projections = Task {
            var projection = RoomProjection()
            for await batch in batches {
                var edits = [Edit<Channel>]()
                for change in batch {
                    guard !Task.isCancelled else { return }
                    edits.append(await projection.edit(change))
                }
                if !Task.isCancelled { sink.yield(.list(edits)) }
            }
        }
        let (alerts, sender) = AsyncStream<RoomAlert>.makeStream(bufferingPolicy: .bufferingNewest(64))
        self.alerts = alerts
        await client.registerNotificationHandler(listener: Incoming(user: try client.userId(), sink: sender,
                                                                    includePreviews: includePreviews))
        await service.start()
    }

    deinit {
        projections.cancel()
        spaceTask.cancel()
        joinedSpacesTask.cancel()
        spaceRefresh.cancel()
        state.cancel()
        result.entriesStream().cancel()
    }

    package func subscribe(_ id: String) async throws {
        try await service.roomListService().resetAndAddRoomSubscriptions(roomIds: [id])
    }
    package func refreshSpaces() { spaceSignal.yield(()) }
    package func more() { result.controller().addOnePage() }
    package func start() async { await service.start() }
    package func stop() async { await service.stop() }
}

package extension Account {
    func sync(includePreviews: @escaping @Sendable () -> Bool = { false }) async throws -> DirectorySync {
        try await DirectorySync(client, includePreviews: includePreviews)
    }
    func open(_ id: String, threadRoot: String? = nil) async throws -> Conversation {
        guard let room = try client.getRoom(roomId: id) else { throw Problem.noRoom }
        return try await Conversation(room, user: credentials.user, threadRoot: threadRoot)
    }
}
