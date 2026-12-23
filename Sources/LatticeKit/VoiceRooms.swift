import Foundation
import MatrixRustSDK

// Element Call uses this room type. io.element.video is a Jitsi room.
private let callRoomType = "org.matrix.msc3417.call"

extension Room {
    func isVoiceChannel() async -> Bool { await voiceChannelType() == true }

    func voiceChannelType() async -> Bool? {
        struct Creation: Decodable { let type: String? }
        guard !isSpace() else { return false }
        guard let state = try? await stateEvents(eventType: .roomCreate).first,
              let creation = try? JSONDecoder().decode(Creation.self, from: Data(state.contentJson.utf8)) else { return nil }
        return creation.type == callRoomType
    }
}

package struct AvailableVoiceRoom: Identifiable, Sendable {
    package let id, title: String
    fileprivate let via: [String]
}

package enum VoiceRoomError: Error {
    case permission, invalidName, linkFailed(String)
}

package extension Account {
    func canCreateVoiceRoom(in spaceID: String) async -> Bool {
        guard let parent = try? room(spaceID), parent.isSpace(), parent.membership() == .joined,
              let info = try? await parent.roomInfo() else { return false }
        return info.powerLevels?.canOwnUserSendState(stateEvent: .spaceChild) == true
    }

    // Only read the Space hierarchy on explicit request. No RTC service is
    // contacted while browsing rooms or joining the underlying Matrix room.
    func availableVoiceRooms(in spaceID: String) async throws -> [AvailableVoiceRoom] {
        // The SDK projects custom Space children as plain rooms. Read the
        // typed hierarchy and verify each direct edge against local Space state.
        struct Summary: Decodable { let room_id: String; let room_type, name: String? }
        struct Page: Decodable { let rooms: [Summary]; let next_batch: String? }
        let parent = try room(spaceID)
        guard parent.isSpace(), parent.membership() == .joined else { throw Problem.noRoom }
        let decoder = JSONDecoder()
        var edges = try await parent.spaceChildren().filter { (try? room($0.key).membership()) != .joined }
        var result = [AvailableVoiceRoom]()
        var cursor: String?
        var visited = Set<String>()
        while !edges.isEmpty {
            try Task.checkCancellation()
            var query = [URLQueryItem(name: "max_depth", value: "1")]
            if let cursor { query.append(URLQueryItem(name: "from", value: cursor)) }
            let response = try await matrixRequest(["rooms", spaceID, "hierarchy"], version: .v1, query: query)
            guard response.status == 200 else { throw URLError(.badServerResponse) }
            let page = try decoder.decode(Page.self, from: response.data)
            for summary in page.rooms {
                guard let via = edges.removeValue(forKey: summary.room_id), summary.room_type == callRoomType else { continue }
                result.append(AvailableVoiceRoom(id: summary.room_id, title: summary.name ?? summary.room_id, via: via))
            }
            guard let next = page.next_batch, visited.insert(next).inserted else { break }
            cursor = next
        }
        return result
    }

    func joinVoiceRoom(_ target: AvailableVoiceRoom) async throws -> String {
        try await client.joinRoomByIdOrAlias(roomIdOrAlias: target.id, serverNames: target.via).id()
    }

    // CreateRoomParameters does not expose custom creation_content or initial
    // state. Use the same signed-in transport as directory search for this call.
    func createVoiceRoom(named name: String, in spaceID: String) async throws -> String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.utf8.count <= 255 else { throw VoiceRoomError.invalidName }
        guard await canCreateVoiceRoom(in: spaceID) else { throw VoiceRoomError.permission }
        let server = try ownServer()
        let initial: [[String: Any]] = [
            ["type": "m.space.parent", "state_key": spaceID, "content": ["via": [server], "canonical": true]],
            ["type": "m.room.join_rules", "state_key": "", "content": [
                "join_rule": "restricted", "allow": [["type": "m.room_membership", "room_id": spaceID]]
            ]],
            ["type": "m.room.history_visibility", "state_key": "", "content": ["history_visibility": "joined"]],
            ["type": "org.matrix.msc4143.rtc.slot", "state_key": "m.call#room",
             "content": ["status": "open", "application": ["type": "m.call"]]]
        ]
        let payload: [String: Any] = [
            "name": title, "preset": "private_chat", "visibility": "private",
            "creation_content": ["type": callRoomType],
            "power_level_content_override": ["events": [
                "m.room.power_levels": 100, "m.room.tombstone": 100, "m.room.encryption": 100,
                "org.matrix.msc3401.call.member": 0, "org.matrix.msc4143.rtc.member": 0, "m.rtc.member": 0
            ]],
            "initial_state": initial
        ]
        let result = try await matrixRequest(["createRoom"], method: "POST",
                                             body: JSONSerialization.data(withJSONObject: payload))
        if result.status == 403 { throw VoiceRoomError.permission }
        guard result.status == 200 else { throw URLError(.badServerResponse) }
        struct CreatedRoom: Decodable { let room_id: String }
        let id = try JSONDecoder().decode(CreatedRoom.self, from: result.data).room_id
        do {
            try await linkVoiceRoom(id, to: spaceID)
        } catch {
            // The Matrix room already exists. Retry only the link to avoid duplicates.
            throw VoiceRoomError.linkFailed(id)
        }
        return id
    }

    func linkVoiceRoom(_ id: String, to spaceID: String) async throws {
        // The parent is already in initial_state. The SDK's two-sided
        // addChildToSpace requires an already-synced child and full local state.
        let via = try JSONEncoder().encode(["via": [ownServer()]])
        let result = try await matrixRequest(["rooms", spaceID, "state", "m.space.child", id],
                                             method: "PUT", body: via)
        guard result.status == 200 else { throw URLError(.badServerResponse) }
    }

    private func ownServer() throws -> String {
        guard let colon = credentials.user.firstIndex(of: ":") else { throw Problem.invalidServer }
        return String(credentials.user[credentials.user.index(after: colon)...])
    }
}
