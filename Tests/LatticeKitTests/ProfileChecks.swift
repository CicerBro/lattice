import Foundation
import LatticeKit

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
