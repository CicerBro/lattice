import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import LatticeKit

struct DraftThumbnail: View {
    let file: URL
    @ViewState private var bitmap: CGImage?

    var body: some View {
        Group {
            if let bitmap {
                Image(decorative: bitmap, scale: 1).resizable().scaledToFill()
            } else {
                Image(systemName: "paperclip")
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .task(id: file) {
            bitmap = nil
            let attachment = Attachment(local: file)
            guard attachment.isImage else { return }
            let image = try? await attachment.displayImage(account: nil, limit: 64)
            if !Task.isCancelled { bitmap = image }
        }
    }
}

// Directory ownership is explicit. Never delete files chosen by the user.
final class ClipboardFiles: NSObject {
    static let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init(UTType.jpeg.identifier)]
    private var owned = Set<URL>()

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(clear),
            name: NSApplication.willTerminateNotification, object: nil)
    }

    func reserve() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "Lattice-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let url = directory.appending(path: "Pasted image.png")
        owned.insert(url)
        return url
    }

    func discard(_ url: URL) {
        guard owned.remove(url) != nil else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @objc func clear() {
        for url in owned { discard(url) }
    }

    // Decode one frame, strip metadata and cap allocations before converting TIFF screenshots.
    @concurrent nonisolated static func writeImage(_ data: Data, to url: URL) async throws {
        try Task.checkCancellation()
        guard data.count <= 80 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? Int,
              let h = properties[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 20_000_000 / h,
              let bitmap = Decode.thumbnail(source, limit: max(w, h)),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileReadCorruptFile) }
        try Task.checkCancellation()
        CGImageDestinationAddImage(destination, bitmap, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}

extension Chat {
    private func acceptsAttachment(_ key: String) -> Bool {
        guard let selected, draftKey(selected) == key, preview || active != nil else { return false }
        guard uploads[key] == nil else {
            notice = "Wait for the current attachment to finish."
            return false
        }
        return true
    }

    func removeAttachment(_ key: String) {
        if let file = files.removeValue(forKey: key) { clipboard.discard(file) }
    }

    func attach(_ urls: [URL], room key: String) {
        guard acceptsAttachment(key) else { return }
        guard urls.count == 1, let file = urls.first, file.isFileURL,
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            notice = "Choose one file to attach."
            return
        }
        guard files[key] != file else { return }
        removeAttachment(key)
        files[key] = file
    }

    func pasteAttachment(_ pasteboard: NSPasteboard, room key: String) -> Bool {
        if pasteboard.availableType(from: [.fileURL]) != nil {
            let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            attach(urls as? [URL] ?? [], room: key)
            return true
        }
        guard let type = pasteboard.availableType(from: ClipboardFiles.imageTypes),
              let data = pasteboard.data(forType: type) else { return false }
        guard acceptsAttachment(key) else { return true }
        guard let url = try? clipboard.reserve() else {
            notice = "Couldn’t create a temporary file for this image."
            return true
        }
        uploads[key] = Task {
            do {
                try await ClipboardFiles.writeImage(data, to: url)
                try Task.checkCancellation()
                removeAttachment(key)
                files[key] = url
            } catch {
                clipboard.discard(url)
                guard !Task.isCancelled else { return }
                notice = "Couldn’t paste this image. Try attaching the original file."
            }
            uploads[key] = nil
        }
        return true
    }
}
