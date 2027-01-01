import SwiftUI
import LatticeKit

struct ViewedImage: Identifiable {
    let id = UUID()
    let file: Attachment
}

extension Chat {
    func openAttachment(_ file: Attachment) {
        if file.isImage { viewedImage = ViewedImage(file: file) }
        else { download(file) }
    }
}

extension View {
    @MainActor func attachmentViewer(_ chat: Chat) -> some View {
        @Bindable var model = chat
        return background {
            GeometryReader { workspace in
                let windowSize = workspace.size
                Color.clear.sheet(item: $model.viewedImage) { item in
                    ImageViewer(chat: chat, file: item.file, windowSize: windowSize)
                }
            }
        }
    }
}

// Plain .fitted can keep the loading sheet's size. Changing this value asks
// SwiftUI to measure the whole sheet again after decoding or window resizing.
private struct ImageSheetSizing: PresentationSizing {
    let imageSize: CGSize

    nonisolated func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(root.sizeThatFits(.unspecified))
    }
}

struct ImageViewer: View {
    let chat: Chat
    let file: Attachment
    let windowSize: CGSize
    @Environment(\.dismiss) private var dismiss
    @ViewState private var bitmap: CGImage?
    @ViewState private var failed = false
    @ViewState private var attempt = 0
    @ViewState private var zoom: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1

    static func fittedSize(_ image: CGSize, in window: CGSize) -> CGSize {
        // Leave 24 points around the sheet and 56 for its controls.
        let scale = min(max(1, window.width - 48) / image.width,
                        max(1, window.height - 104) / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    var body: some View {
        let size = bitmap.map {
            Self.fittedSize(CGSize(width: $0.width, height: $0.height), in: windowSize)
        } ?? CGSize(width: 480, height: 168)
        let compact = size.width < 400
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if !compact {
                    Text(file.name).font(.headline).lineLimit(1).truncationMode(.middle)
                        .layoutPriority(-1).help(file.name)
                    Spacer(minLength: 16)
                }
                HStack(spacing: 4) {
                    Button("Zoom out", systemImage: "minus.magnifyingglass") { zoom = max(1, zoom / 2) }
                        .keyboardShortcut("-").disabled(zoom == 1)
                    Button("Fit to window", systemImage: "arrow.down.right.and.arrow.up.left") { zoom = 1 }
                        .keyboardShortcut("0").disabled(zoom == 1)
                    Button("Zoom in", systemImage: "plus.magnifyingglass") { zoom = min(8, zoom * 2) }
                        .keyboardShortcut("=").disabled(zoom == 8)
                }
                .labelStyle(.iconOnly)
                .disabled(bitmap == nil)
                if compact { Spacer(minLength: 0) }
                Button { chat.download(file) } label: {
                    if compact { Image(systemName: "square.and.arrow.down").accessibilityLabel("Save As…") }
                    else { Label("Save As…", systemImage: "square.and.arrow.down") }
                }
                .keyboardShortcut("s").help("Save As…")
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            .gridProbe("image-controls", area: "viewer")
            Divider()
            ZStack {
                Ink.rail
                if let bitmap {
                    let scale = min(8, max(1, zoom * magnification))
                    ScrollView([.horizontal, .vertical]) {
                        Image(decorative: bitmap, scale: 1)
                            .resizable()
                            .frame(width: size.width * scale, height: size.height * scale)
                            .accessibilityLabel(file.name)
                    }
                    .defaultScrollAnchor(.center)
                    .simultaneousGesture(MagnifyGesture()
                        .updating($magnification) { value, state, _ in state = value.magnification }
                        .onEnded { zoom = min(8, max(1, zoom * $0.magnification)) })
                    .onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
                } else if failed {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.badge.exclamationmark").font(.largeTitle)
                        Text("Couldn’t open this image.")
                        Button("Try Again") { attempt += 1 }
                    }
                } else {
                    ProgressView("Opening image…")
                }
            }
            .frame(height: size.height)
            .gridProbe("image-viewport", area: "viewer")
        }
        .frame(width: max(256, size.width))
        .gridArea("viewer", inset: 0)
        .background(Ink.canvas)
        .presentationSizing(ImageSheetSizing(imageSize: size))
        .task(id: attempt) {
            failed = false
            do {
                let image = try await file.displayImage(account: chat.account)
                if !Task.isCancelled { bitmap = image }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
