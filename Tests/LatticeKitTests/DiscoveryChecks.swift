import LatticeKit
import Foundation

func checkDiscovery(_ account: Account) async throws {
    let rooms = try await account.publicRooms(term: "Park", spaces: false)
    require(rooms.rooms.contains { $0.id == ProcessInfo.processInfo.environment["TEST_PARK"] && !$0.isSpace },
            "discover published chat by name")
    let spaces = try await account.publicRooms(term: "", spaces: true)
    require(spaces.rooms.contains { $0.title == "Studio" && $0.isSpace }
            && !spaces.rooms.contains { $0.title == "Park" }, "discover public Spaces separately")
    let joined = try await account.joinedSpaceIDs()
    require(joined?.count == 4 && joined?.contains(ProcessInfo.processInfo.environment["TEST_VOICE_SPACE"]!) == true,
            "joined Spaces include nested and empty Spaces, excluding regular rooms")
}
