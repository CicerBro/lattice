import Foundation
import LatticeKit

func checkRoomPreviews() {
    let id = "@sam:example.org"
    func preview(_ name: String?, ambiguous: Bool = false) -> String {
        RoomAlert.roomPreview("Hello", userID: id, displayName: name, ambiguous: ambiguous)
    }
    require(preview(" Sam\n  Green ") == "Sam Green: Hello", "room previews keep the sender on one line")
    require(preview(nil) == id + ": Hello" && preview("  ") == preview(nil) &&
            preview("Sam", ambiguous: true) == preview(nil), "missing or ambiguous senders use their Matrix ID")
    require(preview(String(repeating: "a", count: 100)).hasSuffix("…: Hello"), "long sender names leave room for the message")
}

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

func waitForAlert(_ sync: DirectorySync, matching matches: @escaping @Sendable (RoomAlert) -> Bool) async -> Bool {
    await withTaskGroup(of: Bool.self) { tasks in
        tasks.addTask {
            for await alert in sync.alerts where matches(alert) { return true }
            return false
        }
        tasks.addTask {
            try? await Task.sleep(for: .seconds(8))
            return false
        }
        defer { tasks.cancelAll() }
        return await tasks.next() ?? false
    }
}
