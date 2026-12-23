import Foundation
import ImageIO
import UniformTypeIdentifiers
import MatrixRustSDK

package struct ProfileImage: Sendable {
    package let preview: CGImage
    fileprivate let png: Data

    // Re-encode just the visible pixels so photo metadata stays local.
    package static func prepare(_ file: URL) async throws -> Self {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let info = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size <= 32 * 1024 * 1024 else {
            throw CocoaError(.fileReadTooLarge)
        }
        let source = try Data(contentsOf: file, options: .mappedIfSafe)
        let output = NSMutableData()
        guard let image = Decode.thumbnail(source, limit: 512),
              let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileReadCorruptFile) }
        return ProfileImage(preview: image, png: output as Data)
    }
}

package extension Account {
    func ownProfile() async throws -> (name: String?, avatar: String?) {
        let value = try await client.getProfile(userId: credentials.user)
        return (value.displayName, value.avatarUrl)
    }

    func setDisplayName(_ name: String) async throws {
        try await client.setDisplayName(name: name)
    }

    func setProfileImage(_ image: ProfileImage?) async throws -> String? {
        guard let image else {
            try await client.removeAvatar()
            return nil
        }
        try await client.uploadAvatar(mimeType: "image/png", data: image.png)
        return try await client.avatarUrl()
    }
}
