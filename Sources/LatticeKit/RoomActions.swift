import MatrixRustSDK

package extension Account {
    internal func room(_ id: String) throws -> Room {
        guard let room = try client.getRoom(roomId: id) else { throw Problem.noRoom }
        return room
    }

    func setFavourite(_ id: String, value: Bool) async throws {
        try await room(id).setIsFavourite(isFavourite: value, tagOrder: nil)
    }

    // A Space may include unjoined rooms and rooms beyond the sidebar's loaded page.
    // Use the SDK's latest event without opening or changing the active timeline.
    func markAsRead(_ ids: Set<String>, share: Bool) async -> Int {
        var failures = 0
        for room in client.rooms() where ids.contains(room.id()) && room.membership() == .joined && !room.isSpace() {
            if Task.isCancelled { break }
            do {
                let info = try await room.roomInfo()
                if info.numUnreadMessages > 0 || info.numUnreadMentions > 0 {
                    try await room.markAsRead(receiptType: share ? .read : .readPrivate)
                    try await room.markAsRead(receiptType: .fullyRead)
                }
                if info.isMarkedUnread { try await room.setUnreadFlag(newValue: false) }
            } catch { failures += 1 }
        }
        return failures
    }

    func makeRoom(name: String, invite: String? = nil) async throws -> String {
        try await client.createRoom(request: CreateRoomParameters(name: name, isEncrypted: true,
            visibility: .private, preset: .privateChat, invite: invite.map { [$0] }))
    }

    func directChat(with user: String) async throws -> String {
        guard user != credentials.user else { throw Problem.noRoom }
        for existing in try client.getDmRooms(userId: user) where existing.membership() == .joined {
            if await existing.isEncrypted() { return existing.id() }
        }
        return try await client.createRoom(request: CreateRoomParameters(name: nil, isEncrypted: true,
            isDirect: true, visibility: .private, preset: .trustedPrivateChat, invite: [user]))
    }

    func join(_ address: String) async throws -> String {
        try await client.joinRoomByIdOrAlias(roomIdOrAlias: address, serverNames: []).id()
    }

    func invite(_ user: String, to id: String) async throws {
        try await room(id).inviteUserById(userId: user)
    }

    func updateRoom(_ id: String, name: String?, topic: String?) async throws {
        let target = try room(id)
        if let name { try await target.setName(name: name) }
        if let topic { try await target.setTopic(topic: topic) }
    }

    func leave(_ id: String) async throws { try await room(id).leave() }

    func respond(_ id: String, accept: Bool) async throws {
        let target = try room(id)
        guard target.membership() == .invited else { throw Problem.noRoom }
        if accept { try await target.join() }
        else { try await target.leave() }
    }
}
