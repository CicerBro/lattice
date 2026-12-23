import LatticeKit

func checkMembers(_ sender: Account, _ reader: Account, room: String) async throws {
    let people = try await reader.members(in: room)
    let ids = Set(people.map(\.id))
    require(ids.contains(sender.credentials.user) && ids.contains(reader.credentials.user), "joined room members")
    let cached = try await reader.members(in: room, sync: false)
    require(Set(cached.map(\.id)) == ids, "room members available without a second sync")
    _ = try await reader.presence(of: sender.credentials.user)
    print("PASS member presence lookup")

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
