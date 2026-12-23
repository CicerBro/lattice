import Foundation

package struct AccountDevice: Identifiable, Decodable, Sendable {
    package let id: String
    package let name: String?
    private let seen: Int64?
    private let address: String?

    enum CodingKeys: String, CodingKey {
        case id = "device_id", name = "display_name", seen = "last_seen_ts", address = "last_seen_ip"
    }

    package var lastSeenIP: String? {
        guard let ip = address?.trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty else { return nil }
        return ip
    }

    package var lastSeen: Date? {
        seen.map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }
}

package enum DeviceLogoutError: Error {
    case currentDevice, unsupported, rejected
}

// Keep the UIA session tied to the device the user confirmed.
package struct DeviceChallenge: Sendable {
    fileprivate let session: String
    fileprivate let target: String
    fileprivate let account: Account
}

private struct DevicesResponse: Decodable {
    let devices: [AccountDevice]
}

private struct DeviceAuthResponse: Decodable {
    struct Flow: Decodable {
        let stages: [String]
    }
    let flows: [Flow]
    let session: String
}

package extension Account {
    func accountDevices() async throws -> [AccountDevice] {
        let response = try await matrixRequest(["devices"])
        guard response.status == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(DevicesResponse.self, from: response.data).devices
            .sorted { ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast) }
    }

    // Some homeservers accept recent authentication and revoke immediately.
    // Call only after explicit confirmation.
    func signOutDevice(_ device: String) async throws -> DeviceChallenge? {
        guard device != credentials.device else { throw DeviceLogoutError.currentDevice }
        let data = try JSONEncoder().encode(["devices": [device]])
        let response = try await matrixRequest(["delete_devices"], method: "POST", body: data)
        if response.status == 200 { return nil }
        guard response.status == 401 else { throw URLError(.badServerResponse) }
        let auth = try JSONDecoder().decode(DeviceAuthResponse.self, from: response.data)
        guard !auth.session.isEmpty, auth.flows.contains(where: { $0.stages == ["m.login.password"] }) else {
            throw DeviceLogoutError.unsupported
        }
        return DeviceChallenge(session: auth.session, target: device, account: self)
    }

    func finishDeviceLogout(_ challenge: DeviceChallenge, password: String) async throws {
        guard challenge.account === self, challenge.target != credentials.device else {
            throw DeviceLogoutError.rejected
        }
        let body = try JSONSerialization.data(withJSONObject: [
            "devices": [challenge.target],
            "auth": [
                "type": "m.login.password", "session": challenge.session, "password": password,
                "identifier": ["type": "m.id.user", "user": credentials.user]
            ]
        ])
        let response = try await matrixRequest(["delete_devices"], method: "POST", body: body)
        guard response.status == 200 else { throw DeviceLogoutError.rejected }
    }
}
