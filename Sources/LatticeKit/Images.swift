import Foundation
import ImageIO
import MatrixRustSDK

package enum Decode {
    package static func thumbnail(_ data: Data, limit: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return thumbnail(source, limit: limit)
    }

    package static func thumbnail(_ source: CGImageSource, limit: Int) -> CGImage? {
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit
        ] as CFDictionary)
    }
}

package extension Account {
    func avatarURL() async -> String? { try? await client.avatarUrl() }

    func avatar(_ url: String) async throws -> CGImage? {
        guard url.hasPrefix("mxc://") else { return nil }
        let source = try MediaSource.fromUrl(url: url)
        let data = try await client.getMediaThumbnail(mediaSource: source, width: 96, height: 96)
        return Decode.thumbnail(data, limit: 96)
    }
}
