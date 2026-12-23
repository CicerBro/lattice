import Foundation
import MatrixRustSDK

// One short lease per device. A process kill or loss of network cannot
// leave a permanent participant behind. No invite or ring event is sent.
struct RTCMembership: Sendable {
    static let slot = "m.call#room"
    static let slots = ["m.rtc.slot", "org.matrix.msc4143.rtc.slot"]
    private static let lifetime: UInt64 = 120_000
    let room: Room
    let stateKey: String?
    let join, leave: String

    init(room: Room, transport: RTCTransport, user: String, device: String, member: String) throws {
        self.room = room
        func json(_ data: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: data), as: UTF8.self)
        }
        switch transport {
        case .liveKit(let socket):
            stateKey = nil
            func membership(_ value: String) -> [String: Any] {
                ["slot_id": Self.slot, "sticky_key": member, "msc4354_sticky_key": member,
                 "member": ["membership": value, "id": member, "device_id": device, "user_id": user]]
            }
            var event = membership("join")
            event["application"] = ["type": "m.call"]
            event["transports"] = ["published": [["type": "m.livekit", "url": socket]],
                                   "can_subscribe": ["m.livekit"]]
            join = try json(event)
            leave = try json(membership("leave"))
        case .legacy(let url):
            stateKey = "_\(user)_\(device)_m.call"
            join = try json([
                "application": "m.call", "scope": "m.room", "call_id": "", "device_id": device,
                "membershipID": "\(user):\(device)", "expires": Self.lifetime,
                "focus_active": ["type": "livekit", "focus_selection": "oldest_membership"],
                "foci_preferred": [["type": "livekit", "livekit_service_url": url.absoluteString,
                                    "livekit_alias": room.id()]]
            ])
            leave = "{}"
        }
    }

    func publish(joined: Bool) async throws {
        let options = RequestConfigOverride(retryLimit: 0, timeout: 5000)
        let content = joined ? join : leave
        if let stateKey {
            _ = try await room.sendStateEventRaw(eventType: "org.matrix.msc3401.call.member", stateKey: stateKey,
                                                 content: content, requestConfigOverride: options)
        } else {
            _ = try await room.sendStickyRaw(eventType: "m.rtc.member", content: content,
                                             durationMs: Self.lifetime, requestConfigOverride: options)
        }
    }

    static func isOpen(_ content: Data) -> Bool {
        guard let slot = try? JSONSerialization.jsonObject(with: content) as? [String: Any],
              slot["status"] as? String == "open", slot["encryption"] == nil,
              let application = slot["application"] as? [String: Any] else { return false }
        return application["type"] as? String == "m.call"
    }

    static func openSlot(in room: String, account: Account, required: String? = nil) async throws -> String? {
        // A newly subscribed room might not include custom state in sliding sync.
        for type in required.map({ [$0] }) ?? slots {
            let result = try await account.matrixRequest(["rooms", room, "state", type, slot])
            if result.status == 404 { continue }
            guard result.status == 200, isOpen(result.data) else { throw RTCFailure.closed }
            return type
        }
        if required != nil { throw RTCFailure.closed }
        return nil // Older call rooms may support only legacy membership state.
    }
}
