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
        return sheet(item: $model.viewedImage) { item in
            ImageViewer(chat: chat, file: item.file)
        }
    }
}

struct ImageViewer: View {
    let chat: Chat
    let file: Attachment
    @Environment(\.dismiss) private var dismiss
    @ViewState private var bitmap: CGImage?
    @ViewState private var failed = false
    @ViewState private var attempt = 0
    @ViewState private var zoom: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(file.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 16)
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
                Button("Save As…", systemImage: "square.and.arrow.down") { chat.download(file) }
                    .keyboardShortcut("s")
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            GeometryReader { proxy in
                ZStack {
                    Ink.rail
                    if let bitmap {
                        let ratio = min(proxy.size.width / CGFloat(bitmap.width), proxy.size.height / CGFloat(bitmap.height))
                        let scale = ratio * min(8, max(1, zoom * magnification))
                        ScrollView([.horizontal, .vertical]) {
                            Image(decorative: bitmap, scale: 1)
                                .resizable()
                                .frame(width: CGFloat(bitmap.width) * scale, height: CGFloat(bitmap.height) * scale)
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
            }
        }
        .background(Ink.canvas)
        .frame(minWidth: 520, idealWidth: 800, minHeight: 320, idealHeight: 520)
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
