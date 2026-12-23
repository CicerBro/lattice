import Foundation
import LatticeKit

func checkRoomAlerts(_ account: Account, room: String) async throws {
    let saved = try await account.roomAlerts(room)
    for mode in [RoomAlerts.muted, .mentions, .all, .inherit] {
        try await account.setRoomAlerts(mode, for: room)
        for _ in 0..<20 {
            if try await account.roomAlerts(room) == mode { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        require(try await account.roomAlerts(room) == mode, "Matrix room notifications " + mode.rawValue)
    }
    if saved != .inherit { try await account.setRoomAlerts(saved, for: room) }
}
