import Foundation
import MatrixRustSDK

package struct Community: Sendable, Identifiable, Equatable {
    package let id, title: String
    package let avatar: String?
    package let members: Set<String>

    package init(_ id: String, _ title: String, _ members: Set<String>, avatar: String? = nil) {
        self.id = id
        self.title = title
        self.members = members
        self.avatar = avatar
    }
}

package struct SpaceGraph: Sendable {
    package private(set) var roots = [Community]()
    private let nodes: [String: Community]
    private var parents = [String: [String]]()
    private var descendants = [String: Set<String>]()

    package init(_ spaces: [Community]) {
        let nodes = Dictionary(spaces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.nodes = nodes
        for space in spaces {
            for id in space.members where id != space.id {
                parents[id, default: []].append(space.id)
            }
        }
        // Keep cyclic components reachable. Never recurse through an untrusted hierarchy.
        var roots = spaces.filter { parents[$0.id] == nil }
        var reached = Set<String>()
        let initial = roots
        for space in initial + spaces {
            let isRoot = parents[space.id] == nil
            if !isRoot && reached.contains(space.id) { continue }
            if descendants[space.id] != nil { continue }
            if !isRoot { roots.append(space) }
            let subtree = walk(space.id)
            reached.formUnion(subtree.spaces)
            descendants[space.id] = subtree.rooms
        }
        self.roots = roots
    }

    package func space(_ id: String) -> Community? { nodes[id] }
    package func hasParent(_ id: String) -> Bool { parents[id] != nil }

    package func children(_ id: String) -> [Community] {
        guard let node = nodes[id] else { return [] }
        return node.members.compactMap { $0 == id ? nil : nodes[$0] }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    package func parents(of id: String) -> [Community] { (parents[id] ?? []).compactMap { nodes[$0] } }
    // Root badges use the cache. Traverse nested Spaces only when requested.
    package func rooms(in id: String) -> Set<String> { descendants[id] ?? walk(id).rooms }

    private func walk(_ id: String) -> (spaces: Set<String>, rooms: Set<String>) {
        var pending = [id]
        var seen = Set<String>()
        var rooms = Set<String>()
        while let next = pending.popLast() {
            guard seen.insert(next).inserted, let node = nodes[next] else { continue }
            for child in node.members {
                if nodes[child] == nil { rooms.insert(child) }
                else { pending.append(child) }
            }
        }
        return (seen, rooms)
    }
}

extension Room {
    func spaceChildren() async throws -> [String: [String]] {
        struct Child: Decodable { let via: [String] }
        let decoder = JSONDecoder()
        var edges = [String: [String]]()
        for event in try await stateEvents(eventType: .spaceChild) {
            if let child = try? decoder.decode(Child.self, from: Data(event.contentJson.utf8)),
               !child.via.isEmpty { edges[event.stateKey] = child.via }
        }
        return edges
    }
}

package extension Account {
    // The homeserver lists IDs for every membership, including DMs and Spaces.
    // Don't report zero Spaces until the SDK can classify all those rooms.
    func joinedSpaceIDs() async throws -> Set<String>? {
        struct Memberships: Decodable { let joined_rooms: [String] }
        let response = try await matrixRequest(["joined_rooms"])
        guard response.status == 200 else { throw URLError(.badServerResponse) }
        let joined = try JSONDecoder().decode(Memberships.self, from: response.data).joined_rooms
        var spaces = Set<String>()
        for id in joined {
            try Task.checkCancellation()
            guard let room = try client.getRoom(roomId: id), room.membership() == .joined else { return nil }
            if room.isSpace() { spaces.insert(id) }
        }
        return spaces
    }
}

// Track membership separately from filter changes, including Spaces with no rooms.
final class SpaceObserver: SpaceServiceSpaceFiltersListener, SpaceServiceJoinedSpacesListener {
    let changes: AsyncStream<Void>.Continuation
    init(_ changes: AsyncStream<Void>.Continuation) { self.changes = changes }
    func onUpdate(filterUpdates: [SpaceFilterUpdate]) { changes.yield(()) }
    func onUpdate(roomUpdates: [SpaceListUpdate]) { changes.yield(()) }

    static func joined(_ client: Client) async -> [Community] {
        var result = [Community]()
        for room in client.rooms() where room.isSpace() && room.membership() == .joined {
            if Task.isCancelled { return [] }
            let children = (try? await room.spaceChildren()) ?? [:]
            result.append(Community(room.id(), room.displayName() ?? room.rawName() ?? room.id(),
                                    Set(children.keys), avatar: room.avatarUrl()))
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}
