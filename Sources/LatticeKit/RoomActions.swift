import MatrixRustSDK

package extension Account {
    private func room(_ id: String) throws -> Room {
        guard let room = try client.getRoom(roomId: id) else { throw Problem.noRoom }
        return room
    }

    func setFavourite(_ id: String, value: Bool) async throws {
        try await room(id).setIsFavourite(isFavourite: value, tagOrder: nil)
    }
}
