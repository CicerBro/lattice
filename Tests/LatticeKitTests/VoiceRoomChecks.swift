import Foundation
import LatticeKit

func checkVoiceRooms(_ account: Account, member: Account, sync: DirectorySync, entries: inout [Channel]) async throws {
    guard let space = ProcessInfo.processInfo.environment["TEST_VOICE_SPACE"] else { throw Problem.noRoom }
    require(await account.canCreateVoiceRoom(in: space), "voice room creation requires Space edit rights")
    require(!(await member.canCreateVoiceRoom(in: space)), "ordinary members cannot add voice rooms to the Space")
    let id = try await account.createVoiceRoom(named: "Lounge", in: space)
    var linked = false
    var voice = false
    var spaces = [Community]()
    for await change in sync.updates {
        switch change {
        case .list(let diff):
            entries.apply(diff)
            voice = entries.contains { $0.id == id && $0.isVoice && !$0.isDirect }
        case .spaces(let edits):
            spaces.apply(edits)
            linked = spaces.contains { $0.id == space && $0.members.contains(id) }
        case .status: break
        }
        if linked && voice { break }
    }
    require(voice && linked, "persistent voice channel linked to the Space")
    require(try await !account.open(id).encrypted, "voice room is explicitly unencrypted")
    require(try await !account.availableVoiceRooms(in: space).contains { $0.id == id }, "joined voice room hidden from discovery")
    try await checkRTC(account, roomID: id)
    // Let the other account receive the new child edge from sync.
    var available = [AvailableVoiceRoom]()
    for _ in 0..<40 {
        available = try await member.availableVoiceRooms(in: space)
        if !available.isEmpty { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    guard let target = available.first(where: { $0.id == id }) else { throw Problem.noRoom }
    require(try await member.joinVoiceRoom(target) == id, "Space member discovers and joins without a room invitation")
    try await member.leave(id)
}
