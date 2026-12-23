import Foundation
import UniformTypeIdentifiers
import ImageIO
import MatrixRustSDK

package struct Attachment: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case local(URL)
        case matrix(String, thumbnail: String?)
    }
    let source: Source
    package let name, mime: String
    package let size: UInt64?
    package let isImage: Bool
    package var cacheKey: String {
        switch source {
        case .local(let url): return url.absoluteString
        case .matrix(let json, _): return json
        }
    }

    package init(local url: URL) {
        source = .local(url)
        name = url.lastPathComponent
        let type = UTType(filenameExtension: url.pathExtension)
        mime = type?.preferredMIMEType ?? "application/octet-stream"
        size = nil
        isImage = type?.conforms(to: .image) == true
    }

    init?(_ type: MessageType) {
        let media: MediaSource
        let thumb: MediaSource?
        let filename: String
        let contentType: String?
        switch type {
        case .image(let image):
            (media, thumb, filename, contentType, size, isImage) =
                (image.source, image.info?.thumbnailSource, image.filename, image.info?.mimetype, image.info?.size, true)
        case .video(let video):
            (media, thumb, filename, contentType, size, isImage) =
                (video.source, video.info?.thumbnailSource, video.filename, video.info?.mimetype, video.info?.size, false)
        case .audio(let audio):
            (media, thumb, filename, contentType, size, isImage) =
                (audio.source, nil, audio.filename, audio.info?.mimetype, audio.info?.size, false)
        case .file(let file):
            (media, thumb, filename, contentType, size, isImage) =
                (file.source, file.info?.thumbnailSource, file.filename, file.info?.mimetype, file.info?.size, false)
        default: return nil
        }
        let leaf = (filename as NSString).lastPathComponent
        name = leaf.isEmpty || leaf == "." || leaf == ".." || leaf == "/" ? "Attachment" : leaf
        mime = contentType ?? "application/octet-stream"
        source = .matrix(media.toJson(), thumbnail: thumb?.toJson())
    }

    package func preview(account: Account?) async throws -> CGImage? {
        guard isImage else { return nil }
        let data: Data
        switch source {
        case .local: return try await displayImage(account: account, limit: 640)
        case .matrix(let json, let thumbnail):
            guard let client = account?.client else { return nil }
            let media = try MediaSource.fromJson(json: thumbnail ?? json)
            if thumbnail != nil {
                data = try await client.getMediaContent(mediaSource: media, progressWatcher: nil)
            } else if let small = try? await client.getMediaThumbnail(mediaSource: media, width: 640, height: 480),
                      let image = Decode.thumbnail(small, limit: 640) {
                return image
            } else {
                guard let size, size <= 12 * 1024 * 1024 else { return nil }
                data = try await client.getMediaContent(mediaSource: media, progressWatcher: nil)
            }
        }
        return Decode.thumbnail(data, limit: 640)
    }

    // Load the original only on request, decoding directly from its file to a bounded bitmap.
    package func displayImage(account: Account?, limit: Int = 2560) async throws -> CGImage {
        guard isImage else { throw CocoaError(.fileReadUnsupportedScheme) }
        let file = try await mediaFile(account: account)
        return try withExtendedLifetime(file) {
            guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil),
                  let bitmap = Decode.thumbnail(source, limit: limit) else { throw CocoaError(.fileReadCorruptFile) }
            return bitmap
        }
    }

    package func save(to destination: URL, account: Account?) async throws {
        let files = FileManager.default
        let staging = destination.deletingLastPathComponent().appending(path: ".\(UUID().uuidString).part")
        defer { try? files.removeItem(at: staging) }
        let file = try await mediaFile(account: account)
        guard file.url.standardizedFileURL != destination.standardizedFileURL else { return }
        try withExtendedLifetime(file) { try files.copyItem(at: file.url, to: staging) }
        if files.fileExists(atPath: destination.path) {
            _ = try files.replaceItemAt(destination, withItemAt: staging)
        } else {
            try files.moveItem(at: staging, to: destination)
        }
    }
}

package extension Conversation {
    func upload(_ url: URL, caption: String?, replyingTo: String?, mentioning users: [String] = []) async throws {
        let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard properties.isRegularFile == true else { throw CocoaError(.fileReadUnsupportedScheme) }
        let type = UTType(filenameExtension: url.pathExtension)
        let mime = type?.preferredMIMEType ?? "application/octet-stream"
        let size = properties.fileSize.map(UInt64.init)
        let mentions = users.isEmpty ? nil : Mentions(userIds: users, room: false)
        let params = UploadParameters(source: .file(filename: url.path), caption: caption,
                                      formattedCaption: nil, mentions: mentions, inReplyTo: replyingTo)
        let kind: AttachmentKind
        if type?.conforms(to: .image) == true,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
            let info = ImageInfo(height: meta[kCGImagePropertyPixelHeight] as? UInt64,
                width: meta[kCGImagePropertyPixelWidth] as? UInt64, mimetype: mime, size: size,
                thumbnailInfo: nil, thumbnailSource: nil, blurhash: nil, isAnimated: CGImageSourceGetCount(source) > 1)
            kind = .image(imageInfo: info, thumbnailSource: nil)
        } else if type?.conforms(to: .movie) == true {
            kind = .video(videoInfo: VideoInfo(duration: nil, height: nil, width: nil, mimetype: mime,
                size: size, thumbnailInfo: nil, thumbnailSource: nil, blurhash: nil, circle: false), thumbnailSource: nil)
        } else if type?.conforms(to: .audio) == true {
            kind = .audio(audioInfo: AudioInfo(duration: nil, size: size, mimetype: mime))
        } else {
            kind = .file(fileInfo: FileInfo(mimetype: mime, size: size, thumbnailInfo: nil, thumbnailSource: nil))
        }
        let handle = try timeline.sendAttachment(params: params, attachment: kind)
        try await withTaskCancellationHandler { try await handle.join() } onCancel: { handle.cancel() }
    }
}
