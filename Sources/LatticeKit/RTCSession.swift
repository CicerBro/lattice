import Foundation
import MatrixRustSDK

private final class RTCMonitor: RoomInfoListener, RoomStateEventsListener {
    let sink: AsyncStream<RTCFailure>.Continuation

    init(_ sink: AsyncStream<RTCFailure>.Continuation) { self.sink = sink }

    func call(roomInfo: RoomInfo) {
        if roomInfo.membership != .joined { sink.yield(.closed) }
        if roomInfo.encryptionState != .notEncrypted { sink.yield(.encrypted) }
    }

    func onUpdate(events: [RoomStateEvent]) {
        for event in events where event.stateKey == RTCMembership.slot {
            if !RTCMembership.isOpen(Data(event.contentJson.utf8)) { sink.yield(.closed) }
        }
    }
}

package final class RTCSession: Sendable {
    package let url, token: String
    package let failures: AsyncStream<RTCFailure>
    private let lifetime: Task<Void, Never>

    fileprivate init(_ membership: RTCMembership, endpoint: RTCEndpoint, account: Account, slotType: String?) {
        url = endpoint.url
        token = endpoint.jwt
        let (stream, sink) = AsyncStream<RTCFailure>.makeStream(bufferingPolicy: .bufferingNewest(1))
        failures = stream
        let room = membership.room
        let monitor = RTCMonitor(sink)
        let info = room.subscribeToRoomInfoUpdates(listener: monitor)
        let slots = RTCMembership.slots.map {
            room.subscribeToStateEvents(eventType: stateEventTypeFromString(s: $0), listener: monitor)
        }
        lifetime = Task {
            do {
                while !Task.isCancelled {
                    // Sliding sync may omit changes to custom slot state.
                    // Check only while participating, even after navigating away.
                    if let slotType {
                        for _ in 0..<4 {
                            try await Task.sleep(for: .seconds(15))
                            _ = try await RTCMembership.openSlot(in: room.id(), account: account, required: slotType)
                        }
                    } else {
                        try await Task.sleep(for: .seconds(60))
                        _ = try await RTCMembership.openSlot(in: room.id(), account: account)
                    }
                    guard room.membership() == .joined else { throw RTCFailure.closed }
                    guard try await room.latestEncryptionState() == .notEncrypted else { throw RTCFailure.encrypted }
                    try Task.checkCancellation()
                    try await membership.publish(joined: true)
                }
            } catch {
                if !Task.isCancelled { sink.yield(error as? RTCFailure ?? .membership) }
            }
            info.cancel()
            for handle in slots { handle.cancel() }
            sink.finish()
            // The refresh task may be cancelled. Submit leave separately after
            // any in-flight refresh has finished to preserve server ordering.
            await Task { try? await membership.publish(joined: false) }.value
        }
    }

    deinit { lifetime.cancel() }

    package func leave() async {
        lifetime.cancel()
        await lifetime.value
    }
}

package extension Account {
    func joinRTC(roomID: String) async throws -> RTCSession {
        guard let room = try? room(roomID), room.membership() == .joined,
              await room.isVoiceChannel() else { throw RTCFailure.closed }
        guard try await room.latestEncryptionState() == .notEncrypted else { throw RTCFailure.encrypted }
        let slotType = try await RTCMembership.openSlot(in: roomID, account: self)
        let transport = try await RTCTransport.discover(client, server: credentials.server, hasSlot: slotType != nil)
        let id = UUID().uuidString
        let membership = try RTCMembership(room: room, transport: transport, user: credentials.user,
                                           device: credentials.device, member: id)
        try Task.checkCancellation()
        let endpoint: RTCEndpoint
        do {
            endpoint = try await transport.authorize(self, room: roomID, member: id)
        } catch { throw RTCFailure.authorization }
        try Task.checkCancellation()
        guard room.membership() == .joined, try await room.latestEncryptionState() == .notEncrypted else {
            throw RTCFailure.closed
        }
        do {
            try await membership.publish(joined: true)
            try Task.checkCancellation()
            return RTCSession(membership, endpoint: endpoint, account: self, slotType: slotType)
        } catch {
            await Task { try? await membership.publish(joined: false) }.value
            throw RTCFailure.membership
        }
    }
}
