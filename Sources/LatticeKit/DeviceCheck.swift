import Foundation
import MatrixRustSDK

enum CheckEvent: Sendable, Equatable {
    case invitation(flow: String, device: String, name: String?)
    case accepted, started, cancelled, failed, finished
    case compare([String])
}

private final class CheckListener: SessionVerificationControllerDelegate {
    let owner: String
    let events: AsyncStream<CheckEvent>.Continuation

    init(_ owner: String, _ events: AsyncStream<CheckEvent>.Continuation) {
        self.owner = owner
        self.events = events
    }

    func didReceiveVerificationRequest(details: SessionVerificationRequestDetails) {
        guard details.senderProfile.userId == owner else { return }
        events.yield(.invitation(flow: details.flowId, device: details.deviceId, name: details.deviceDisplayName))
    }
    func didAcceptVerificationRequest() { events.yield(.accepted) }
    func didStartSasVerification() { events.yield(.started) }
    func didReceiveVerificationData(data: SessionVerificationData) {
        switch data {
        case .emojis(let emojis, _) where emojis.count == 7:
            events.yield(.compare(emojis.map { $0.symbol() }))
        case .decimals(let values) where values.count == 3:
            events.yield(.compare(values.map(String.init)))
        default: events.yield(.failed)
        }
    }
    func didCancel() { events.yield(.cancelled) }
    func didFail() { events.yield(.failed) }
    func didFinish() { events.yield(.finished) }
}

final class DeviceCheck: Sendable {
    private let controller: SessionVerificationController
    private let listener: CheckListener
    let events: AsyncStream<CheckEvent>

    init(_ account: Account) async throws {
        controller = try await account.client.getSessionVerificationController()
        let (stream, sink) = AsyncStream<CheckEvent>.makeStream()
        events = stream
        listener = CheckListener(account.credentials.user, sink)
        controller.setDelegate(delegate: listener)
    }

    deinit {
        controller.setDelegate(delegate: nil)
        listener.events.finish()
    }

    func request() async throws { try await controller.requestDeviceVerification() }
    func accept(_ flow: String) async throws {
        try await controller.acknowledgeVerificationRequest(senderId: listener.owner, flowId: flow)
        try await controller.acceptVerificationRequest()
    }
    func start() async throws { try await controller.startSasVerification() }
    func match() async throws { try await controller.approveVerification() }
    func mismatch() async throws { try await controller.declineVerification() }
    func cancel() async throws { try await controller.cancelVerification() }
}
