import Foundation
import LatticeKit

func checkRTC(_ account: Account, roomID: String) async throws {
    let session = try await account.joinRTC(roomID: roomID)
    require(session.url == "wss://sfu.invalid" && session.token == "fixture",
            "SDK MatrixRTC discovery and token exchange with loopback service")
    try await Task.sleep(for: .milliseconds(300))
    await session.leave()
    await session.leave()
    for await failure in session.failures { throw failure }
    require(try await !account.open(roomID).encrypted, "leaving a call preserves room membership")
}
