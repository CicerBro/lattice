import Foundation
import Observation

@MainActor @Observable
package final class Verification {
    package enum Phase: Equatable {
        case idle, unavailable, waiting, exchanging, approving, finished, cancelled, failed
        case invited(device: String, name: String?)
        case comparing([String])
    }

    package private(set) var phase: Phase = .idle
    package private(set) var ready = false
    private var check: DeviceCheck?
    private var flow: String?
    private var timeout: Task<Void, Never>?
    private var sequence = UUID()

    package init() {}

    package func watch(_ account: Account) async {
        let session = UUID()
        sequence = session
        defer {
            if sequence == session {
                timeout?.cancel()
                check = nil
                ready = false
                if phase != .unavailable { phase = .idle }
                flow = nil
            }
        }
        do {
            let client = try await DeviceCheck(account)
            guard !Task.isCancelled, sequence == session else { return }
            check = client
            phase = .idle
            ready = true
            for await event in client.events {
                guard !Task.isCancelled, sequence == session else { break }
                await receive(event)
            }
        } catch {
            if !Task.isCancelled && sequence == session {
                phase = .unavailable
            }
        }
    }

    private func receive(_ event: CheckEvent) async {
        switch (phase, event) {
        case (.idle, .invitation(let id, let device, let name)):
            flow = id
            phase = .invited(device: device, name: name)
            armTimeout()
        case (.waiting, .accepted):
            phase = .exchanging
            await perform { try await $0.start() }
        case (.exchanging, .compare(let values)):
            phase = .comparing(values)
        case (.comparing(let shown), .compare(let values)) where shown != values:
            await cancel()
        case (.approving, .finished):
            finish(.finished)
        case (_, .cancelled) where active:
            finish(.cancelled)
        case (_, .failed) where active:
            finish(.failed)
        default: break
        }
    }

    private var active: Bool {
        switch phase {
        case .waiting, .exchanging, .comparing, .approving: true
        default: false
        }
    }

    private func armTimeout() {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(300)) } catch { return }
            await self?.cancel()
        }
    }

    private func perform(_ action: (DeviceCheck) async throws -> Void) async {
        guard let check else { return }
        do { try await action(check) }
        catch {
            if self.check === check && active { finish(.failed) }
        }
    }

    private func finish(_ result: Phase) {
        timeout?.cancel()
        flow = nil
        phase = result
    }

    package func request() async {
        guard ready, phase == .idle else { return }
        phase = .waiting
        armTimeout()
        await perform { try await $0.request() }
    }

    package func accept() async {
        guard case .invited = phase, let flow else { return }
        phase = .exchanging
        await perform { try await $0.accept(flow) }
    }

    package func respond(to values: [String], match: Bool) async {
        guard phase == .comparing(values) else { return }
        if match {
            phase = .approving
            await perform { try await $0.match() }
        } else {
            finish(.cancelled)
            try? await check?.mismatch()
        }
    }

    package func cancel() async {
        let started = active
        finish(.idle)
        if started { try? await check?.cancel() }
    }
}
