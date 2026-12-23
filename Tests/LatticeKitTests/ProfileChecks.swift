import Foundation
import LatticeKit

func checkDeviceAddresses() throws {
    let json = """
    [{"device_id":"OTHER","last_seen_ip":"2001:db8::1"},
     {"device_id":"CURRENT","last_seen_ip":"192.0.2.1","last_seen_ts":12000},
     {"device_id":"ABSENT"},
     {"device_id":"EMPTY","last_seen_ip":" "},
     {"device_id":"NULL","last_seen_ip":null}]
    """
    let devices = try JSONDecoder().decode([AccountDevice].self, from: Data(json.utf8))
    require(devices[0].lastSeenIP == "2001:db8::1" && devices[0].lastSeen == nil,
            "IPv6 address independent of timestamp")
    require(devices[1].lastSeenIP == "192.0.2.1" && devices[1].lastSeen?.timeIntervalSince1970 == 12,
            "IPv4 address and last-seen timestamp stay with the same device")
    require(devices.dropFirst(2).allSatisfy { $0.lastSeenIP == nil }, "missing, blank and null IPs are unavailable")
}

// Two disposable sessions of the same loopback user. The second session is revoked.
func checkProfile(_ account: Account, other: Account, password: String) async throws {
    let own = account.credentials.device
    let remote = other.credentials.device
    let devices = try await account.accountDevices()
    require(devices.contains { $0.id == own } && devices.contains { $0.id == remote }, "both sessions listed")
    do {
        _ = try await account.signOutDevice(own)
        require(false, "self revocation allowed")
    } catch DeviceLogoutError.currentDevice { print("PASS device manager protects current session") }

    let image = try await ProfileImage.prepare(URL(fileURLWithPath: "sample.png"))
    require(image.preview.width == 96 && image.preview.height == 96, "profile photo resized without enlarging")
    try await account.setDisplayName("Ben Studio")
    let url = try await account.setProfileImage(image)
    let profile = try await other.ownProfile()
    require(profile.name == "Ben Studio" && url != nil && profile.avatar == url, "display name and new photo visible across devices")
    _ = try await account.setProfileImage(nil)
    let updated = try await other.ownProfile()
    require(updated.avatar == nil || updated.avatar == "", "profile photo removed")

    if let challenge = try await account.signOutDevice(remote) {
        try await account.finishDeviceLogout(challenge, password: password)
    }
    let remaining = try await account.accountDevices()
    require(!remaining.contains { $0.id == remote } && remaining.contains { $0.id == own }, "signed out only the selected remote device")
}
