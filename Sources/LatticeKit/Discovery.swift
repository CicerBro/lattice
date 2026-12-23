import Foundation

package struct PublicRoom: Decodable, Identifiable, Sendable {
    package let id: String
    package var name, alias, topic, avatar: String?
    package var members: Int?
    var type: String?
    package var isSpace: Bool { type == "m.space" }
    package var title: String { name ?? alias ?? id }

    enum CodingKeys: String, CodingKey {
        case id = "room_id", name, alias = "canonical_alias", topic, avatar = "avatar_url"
        case members = "num_joined_members", type = "room_type"
    }

    package init(_ id: String, name: String, members: Int, isSpace: Bool) {
        self.id = id
        self.name = name
        self.members = members
        self.type = isSpace ? "m.space" : nil
    }
}

package struct DirectoryPage: Decodable, Sendable {
    package var rooms: [PublicRoom]
    package let next: String?
    enum CodingKeys: String, CodingKey {
        case rooms = "chunk", next = "next_batch"
    }
}

package extension Account {
    // The pinned SDK's RoomDescription omits room_type. Ask the homeserver
    // for the appropriate directory entries, then join by ID through the SDK.
    func publicRooms(term: String, spaces: Bool, since: String? = nil) async throws -> DirectoryPage {
        struct Request: Encodable {
            struct Filter: Encodable {
                let generic_search_term: String?
                let room_types: [String?]
            }
            let filter: Filter
            let limit = 24
            let since: String?
        }
        let filter = Request.Filter(generic_search_term: term.isEmpty ? nil : term,
                                    room_types: [spaces ? "m.space" : nil])
        let body = try JSONEncoder().encode(Request(filter: filter, since: since))
        let response = try await matrixRequest(["publicRooms"], method: "POST", body: body)
        guard response.status == 200 else { throw URLError(.badServerResponse) }
        var page = try JSONDecoder().decode(DirectoryPage.self, from: response.data)
        // Older homeservers can ignore filters. Keep results unique for SwiftUI.
        var seen = Set<String>()
        page.rooms = page.rooms.filter {
            $0.id.hasPrefix("!") && $0.isSpace == spaces && seen.insert($0.id).inserted
        }
        return page
    }
}
