import LatticeKit
import Foundation

private func changed(_ sync: DirectorySync, entries: inout [Channel], id: String,
                     invited: Bool, direct: Bool = false) async throws -> Channel {
    for await item in sync.updates {
        guard case let .list(diff) = item else { continue }
        entries.apply(diff)
        if let room = entries.first(where: { $0.id == id && $0.invited == invited && (!direct || $0.isDirect) }) {
            return room
        }
    }
    throw Problem.noRoom
}

func checkRooms(_ sync: DirectorySync, entries: inout [Channel], recipient: Account, creator: Account) async throws {
    let user = recipient.credentials.user
    let privateID = try await creator.makeRoom(name: "Book club")
    try await creator.updateRoom(privateID, name: "Books", topic: "Reading list")
    try await creator.invite(user, to: privateID)
    print("PASS rename, topic and invite")
    _ = try await changed(sync, entries: &entries, id: privateID, invited: true)
    try await recipient.respond(privateID, accept: false)
    print("PASS private room creation and decline")
    let direct = try await creator.directChat(with: user)
    let invitation = try await changed(sync, entries: &entries, id: direct, invited: true)
    require(invitation.invited, "direct chat invitation")
    try await recipient.respond(direct, accept: true)
    // The m.direct account-data update can follow the join in a later sync.
    let accepted = try await changed(sync, entries: &entries, id: direct, invited: false, direct: true)
    require(accepted.isDirect, "accepted direct chat appears in Direct Messages")
    require(try await recipient.open(direct).encrypted, "direct chat encrypted after accepting")
    require(try await creator.directChat(with: user) == direct, "reuse existing direct chat")
    let writer = try await creator.open(direct)
    try await writer.send("Hello")
    let notified = await waitForAlert(sync) {
        $0.room == direct && $0.isDirect && !$0.mention &&
        $0.body(showPreview: true) == "Hello" && $0.body(showPreview: false) == "New message"
    }
    require(notified, "Matrix notification for an encrypted DM without a mention")
    try await recipient.leave(direct)
    let park = try await recipient.join("#park:localhost")
    let joined = try await changed(sync, entries: &entries, id: park, invited: false)
    require(joined.id == ProcessInfo.processInfo.environment["TEST_PARK"] && !joined.invited,
            "join the expected room by alias")
    try await recipient.leave(park)
}
