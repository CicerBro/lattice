import Foundation
import MatrixRustSDK

// The SDK removes its decrypted temporary file when the last handle is dropped.
package final class PlaybackFile: Sendable {
    package let url: URL
    private let handle: MediaFileHandle?

    init(_ url: URL, handle: MediaFileHandle? = nil) {
        self.url = url
        self.handle = handle
    }
}

package extension Attachment {
    var isVideo: Bool { mime.hasPrefix("video/") }
    var playable: Bool { isVideo || mime.hasPrefix("audio/") }

    func playback(account: Account?) async throws -> PlaybackFile {
        guard playable else { throw CocoaError(.fileReadUnsupportedScheme) }
        return try await mediaFile(account: account)
    }

    internal func mediaFile(account: Account?) async throws -> PlaybackFile {
        try Task.checkCancellation()
        switch source {
        case .local(let url):
            guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
            return PlaybackFile(url)
        case .matrix(let json, _):
            guard let account else { throw Problem.noRoom }
            let media = try MediaSource.fromJson(json: json)
            let handle = try await account.client.getMediaFile(mediaSource: media, filename: nil,
                mimeType: mime, useCache: false, tempDir: nil, progressWatcher: nil)
            try Task.checkCancellation()
            return PlaybackFile(URL(filePath: try handle.path()), handle: handle)
        }
    }
}
