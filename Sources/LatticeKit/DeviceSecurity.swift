import MatrixRustSDK

package struct DeviceSecurity: Sendable, Equatable {
    package enum Trust: Sendable { case unknown, verified, unverified }
    package enum Recovery: Sendable { case unknown, disabled, incomplete, enabled }
    package let trust: Trust
    package let recovery: Recovery
    package let hasBackup: Bool?

    package var canSetUp: Bool {
        trust == .verified && recovery == .disabled && hasBackup == false
    }
}

private final class RecoveryProgress: EnableRecoveryProgressListener {
    func onUpdate(status: EnableRecoveryProgress) {}
}

package extension Account {
    func security() async -> DeviceSecurity {
        let encryption = client.encryption()
        await encryption.waitForE2eeInitializationTasks()
        let exists = try? await encryption.backupExistsOnServer()
        let trust: DeviceSecurity.Trust = switch encryption.verificationState() {
        case .unknown: .unknown
        case .verified: .verified
        case .unverified: .unverified
        }
        let recovery: DeviceSecurity.Recovery = switch encryption.recoveryState() {
        case .unknown: .unknown
        case .enabled: .enabled
        case .incomplete: .incomplete
        case .disabled: .disabled
        }
        return DeviceSecurity(trust: trust, recovery: recovery, hasBackup: exists)
    }

    func setUpRecovery() async throws -> String {
        guard await security().canSetUp else { throw Problem.noSecrets }
        return try await client.encryption().enableRecovery(waitForBackupsToUpload: false,
                                                            key: nil, progressListener: RecoveryProgress())
    }
}
