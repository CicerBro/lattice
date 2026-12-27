import LatticeKit
import SwiftUI

// Instances belong to a single session. A pending fetch is shared across visible rows.
final class Pictures {
    let account: Account?
    private let cache = NSCache<NSString, NSImage>()
    private var pending = [String: Task<NSImage?, Never>]()

    // Keep requests waiting for a slot cancellable by their row. Share work
    // already in flight and give the oldest waiting row the next slot.
    private var slots = 4
    private var waiting = [CheckedContinuation<Void, Never>]()

    private func acquire() async {
        if slots > 0 { slots -= 1 }
        else { await withCheckedContinuation { waiting.append($0) } }
    }

    private func release() {
        if waiting.isEmpty { slots += 1 }
        else { waiting.removeFirst().resume() }
    }

    init(_ account: Account? = nil) {
        self.account = account
        cache.totalCostLimit = 32 * 1024 * 1024
        cache.countLimit = 512
    }

    func image(_ key: String, load: @escaping @Sendable () async throws -> CGImage?) async -> NSImage? {
        if let value = cache.object(forKey: key as NSString) { return value }
        if let request = pending[key] { return await request.value }
        guard !Task.isCancelled else { return nil }
        await acquire()
        defer { release() }
        guard !Task.isCancelled else { return nil }
        if let value = cache.object(forKey: key as NSString) { return value }
        if let request = pending[key] { return await request.value }
        let request = Task<NSImage?, Never> {
            guard let cg = try? await load() else { return nil }
            let image = NSImage(cgImage: cg, size: .zero)
            cache.setObject(image, forKey: key as NSString, cost: cg.bytesPerRow * cg.height)
            return image
        }
        pending[key] = request
        defer { pending[key] = nil }
        return await request.value
    }

    func avatar(_ source: String?) async -> NSImage? {
        guard let source else { return nil }
        return await image(source) { [account] in
            if let account { return try await account.avatar(source) }
            return try await Self.sample(source)
        }
    }

    @concurrent nonisolated static func sample(_ id: String) async throws -> CGImage? {
        let options = ["mira":"Animals/Parrot", "theo":"Animals/Owl", "jules":"Nature/Lightning",
                       "@robin:studio.local":"Animals/Penguin", "studio":"Nature/Earth",
                       "lab":"Flowers/Dahlia", "listening":"Instruments/Guitar", "photo":"Animals/Zebra"]
        guard let path = options[id] else { return nil }
        let data = try Data(contentsOf: URL(filePath: "/Library/User Pictures/\(path).heic"))
        return Decode.thumbnail(data, limit: 96)
    }
}

struct Avatar: View {
    let pictures: Pictures
    let url: String?
    let title: String
    let size: CGFloat
    var round = true
    @ViewState private var bitmap: NSImage?
    var body: some View {
        ZStack {
            Rectangle().fill(Color.indigo.gradient)
            Text(title.prefix(1).uppercased()).font(.system(size: min(16, size * 0.6), weight: .semibold)).foregroundStyle(.white)
            if let bitmap { Image(nsImage: bitmap).resizable().scaledToFill() }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: round ? size/2 : 12))
        .accessibilityHidden(true)
        .task(id: url) {
            bitmap = nil
            let loaded = await pictures.avatar(url)
            if !Task.isCancelled { bitmap = loaded }
        }
    }
}

final class PictureView: NSImageView {
    private var request: Task<Void, Never>?
    private var key: String?
    private weak var cache: Pictures?

    func load(_ source: String?, from pictures: Pictures, radius: CGFloat) {
        guard key != source || cache !== pictures else { return }
        cache = pictures
        key = source
        request?.cancel()
        image = nil
        guard let source else { return }
        imageScaling = .scaleAxesIndependently
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerRadius = radius
        request = Task { [weak self] in
            let result = await pictures.avatar(source)
            if !Task.isCancelled { self?.image = result }
        }
    }
}
