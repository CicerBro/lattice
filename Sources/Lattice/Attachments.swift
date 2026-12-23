import SwiftUI
import LatticeKit

struct MessageBox: View {
    let chat: Chat
    let room: Channel
    private var file: URL? { chat.files[room.id] }
    private var sending: Bool { chat.uploads[room.id] != nil }
    private var empty: Bool {
        file == nil && (chat.drafts[room.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            if let file {
                HStack(spacing: 8) {
                    Image(systemName: "paperclip")
                    Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if sending {
                        ProgressView().controlSize(.small)
                        Text("Uploading…")
                    } else {
                        Button { chat.files[room.id] = nil } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help("Remove attachment").accessibilityLabel("Remove attachment")
                    }
                }
                .padding(.horizontal, 16).frame(height: 40)
                Divider()
            }
            HStack(spacing: 8) {
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = false
                    panel.prompt = "Attach"
                    guard let window = NSApp.keyWindow else { return }
                    panel.beginSheetModal(for: window) { response in
                        guard response == .OK, let url = panel.url, chat.selected == room.id else { return }
                        chat.files[room.id] = url
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 20)).frame(width: 28, height: 32)
                }.buttonStyle(.plain).foregroundStyle(Ink.secondary).help("Attach a file")
                    .accessibilityLabel("Attach a file").disabled(sending)
                Composer(roomID: room.id, replyID: chat.replies[room.id]?.eventID, file: file,
                         text: Binding(get: { chat.drafts[room.id] ?? "" }, set: { chat.drafts[room.id] = $0 }),
                         placeholder: file == nil ? "Message #\(room.title)" : "Add a caption…") { chat.send(room.id) }
                Button { chat.send(room.id) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                }.disabled(empty || sending).buttonStyle(.plain).foregroundStyle(Ink.accent)
                    .help("Send (Return)").accessibilityLabel("Send")
            }
            .padding(.horizontal, 16).frame(height: 56)
        }
        .disabled(!chat.preview && chat.active == nil)
        .background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.edge))
        .padding(6) // grid: ok measured composer inset
    }
}

extension Chat {
    func sendFile(_ file: URL, room: String) {
        let caption = drafts[room]
        let reply = replies[room]
        if preview {
            let body = caption.flatMap { $0.isEmpty ? nil : $0 } ?? file.lastPathComponent
            var post = Post(UUID().uuidString, user, "Robin", body,
                            Date(), eventID: UUID().uuidString, quote: reply)
            post.avatar = user
            post.attachment = Attachment(local: file)
            posts.append(post)
            history[room] = posts
            files[room] = nil
            drafts[room] = nil
            replies[room] = nil
            jump += 1
        } else if let active, let account {
            uploads[room] = Task {
                do {
                    try await active.upload(file, caption: caption == "" ? nil : caption, replyingTo: reply?.eventID)
                    guard self.account === account else { return }
                    files[room] = nil
                    if drafts[room] == caption { drafts[room] = nil }
                    if replies[room] == reply { replies[room] = nil }
                    if room == selected { jump += 1 }
                } catch {
                    guard self.account === account else { return }
                    notice = "Couldn’t upload \(file.lastPathComponent). Your attachment is still in the draft."
                }
                uploads[room] = nil
            }
        }
    }

    func download(_ file: Attachment) {
        guard let window = NSApp.keyWindow else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        let client = account
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task {
                do { try await file.save(to: url, account: client) }
                catch { self.notice = "Couldn’t save \(file.name). Check the destination and try again." }
            }
        }
    }
}

extension Attachment {
    var playerHeight: CGFloat { isVideo ? 208 : 48 }
    var rowHeight: CGFloat { isImage ? 176 : playable ? playerHeight + 64 : 56 }
}

final class MediaButton: NSButton {
    private var request: Task<Void, Never>?
    private var file: Attachment?
    var download: ((Attachment) -> Void)?

    init() {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        imageScaling = .scaleProportionallyUpOrDown
        lineBreakMode = .byTruncatingMiddle
        target = self
        action = #selector(save)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func save() {
        if let file { download?(file) }
    }

    func configure(_ media: Attachment?, pictures: Pictures) {
        isHidden = media == nil
        guard media != file else { return }
        file = media
        request?.cancel()
        image = nil
        guard let media else { return }
        layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.10).cgColor
        toolTip = "Save " + media.name
        setAccessibilityLabel("Save " + media.name)
        imageScaling = .scaleNone
        imagePosition = .imageLeft
        image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        title = "  " + media.name
        guard media.isImage else { return }
        request = Task { [weak self] in
            let bitmap = await pictures.image("attachment:" + media.cacheKey) { [account = pictures.account] in
                try await media.preview(account: account)
            }
            guard !Task.isCancelled, let bitmap, let self else { return }
            self.imageScaling = .scaleProportionallyUpOrDown
            self.imagePosition = .imageOnly
            self.image = bitmap
            self.superview?.needsLayout = true
            self.layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    func layoutMedia(bottom: CGFloat, available: CGFloat) {
        guard let file else { return }
        let height: CGFloat = file.isImage ? 164 : 44
        let aspect = imagePosition == .imageOnly ? (image?.size.width ?? 1) / max(1, image?.size.height ?? 1) : 2
        let width: CGFloat = file.isImage ? min(360, height * aspect) : 280
        frame = NSRect(x: 72, y: bottom - height, width: min(available, max(48, width)), height: height)
    }
}
