import LatticeKit

func checkPresence() {
    require(Presence.offlineReport(lastActiveAgoMs: nil, currentlyActive: nil, status: nil) == nil,
            "bare offline response doesn't establish presence")
    require(Presence.offlineReport(lastActiveAgoMs: 92, currentlyActive: nil, status: nil) == .recentlyActive,
            "recent activity is distinct from online presence")
    require(Presence.offlineReport(lastActiveAgoMs: 300_000, currentlyActive: nil, status: nil) == .offline,
            "older activity preserves offline presence")
}

func checkMembers(_ sender: Account, _ reader: Account, room: String) async throws {
    let people = try await reader.members(in: room)
    let ids = Set(people.map(\.id))
    require(ids.contains(sender.credentials.user) && ids.contains(reader.credentials.user), "joined room members")
    let cached = try await reader.members(in: room, sync: false)
    require(Set(cached.map(\.id)) == ids, "room members available without a second sync")
    require(try await sender.presence(of: reader.credentials.user) == .online, "member sharing online presence")
    require(try await reader.presence(of: sender.credentials.user) == .recentlyActive,
            "recent message sender using Sliding Sync without publishing presence")

    let updates = try reader.typingUpdates(in: room)
    try await sender.setTyping(true, in: room)
    let received = await withTaskGroup(of: Bool.self) { group in
        group.addTask {
            for await authors in updates where authors.contains(sender.credentials.user) {
                return !authors.contains(reader.credentials.user)
            }
            return false
        }
        group.addTask {
            try? await Task.sleep(for: .seconds(8))
            return false
        }
        defer { group.cancelAll() }
        return await group.next() ?? false
    }
    try await sender.setTyping(false, in: room)
    require(received, "typing notification on second client")
}
