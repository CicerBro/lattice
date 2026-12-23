import SwiftUI
import LatticeKit

struct MessageBox: View {
    let chat: Chat
    let room: Channel
    @ViewState private var dropping = false

    var body: some View {
        let key = chat.draftKey(room.id)
        let file = chat.files[key]
        let sending = chat.uploads[key] != nil
        let empty = file == nil && (chat.drafts[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let destination = chat.threadRoot != nil ? "Reply in thread" : "Message #\(room.title)"
        VStack(spacing: 0) {
            if let file {
                HStack(spacing: 8) {
                    DraftThumbnail(file: file)
                    Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if sending {
                        ProgressView().controlSize(.small)
                        Text("Processing…")
                    } else {
                        Button { chat.removeAttachment(key) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help("Remove attachment").accessibilityLabel("Remove attachment")
                    }
                }
                .padding(.horizontal, 16).frame(height: 40)
                Divider()
            } else if sending {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Preparing image…")
                    Spacer()
                }.padding(.horizontal, 16).frame(height: 40)
            }
            HStack(spacing: 8) {
                Button {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = false
                    panel.prompt = "Attach"
                    guard let window = NSApp.keyWindow else { return }
                    panel.beginSheetModal(for: window) { response in
                        guard response == .OK, let url = panel.url else { return }
                        chat.attach([url], room: key)
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 20)).frame(width: 28, height: 32)
                }.buttonStyle(.plain).foregroundStyle(Ink.secondary).help("Attach a file")
                    .accessibilityLabel("Attach a file").disabled(sending)
                InteractiveComposer(chat: chat, roomID: key, replyID: chat.replies[key]?.eventID, file: file,
                                    text: Binding(get: { chat.drafts[key] ?? "" }, set: { chat.drafts[key] = $0 }),
                                    placeholder: file == nil ? destination : "Add a caption…") { chat.send(key) }
                Button { chat.send(key) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 26))
                }.disabled(empty || sending).buttonStyle(.plain).foregroundStyle(Ink.accent)
                    .help("Send (Return)").accessibilityLabel("Send")
            }
            .padding(.horizontal, 16).frame(height: 56)
        }
        .disabled(!chat.preview && chat.active == nil)
        .background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(dropping ? Ink.accent : Ink.edge, lineWidth: dropping ? 2 : 1))
        .dropDestination(for: URL.self, isEnabled: !sending && (chat.preview || chat.active != nil)) { urls, _ in
            chat.attach(urls, room: key)
        }
        .onDropSessionUpdated { session in
            dropping = session.phase == .entering || session.phase == .active
        }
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
            post.mentions = Mention.ids(in: body)
            post.attachment = Attachment(local: file)
            appendPreview(post, key: room)
            files[room] = nil
            drafts[room] = nil
            replies[room] = nil
            jump += 1
        } else if let active, let account {
            uploads[room] = Task {
                do {
                    try await active.upload(file, caption: caption == "" ? nil : caption, replyingTo: reply?.eventID,
                                            mentioning: Mention.ids(in: caption ?? ""))
                    guard self.account === account else { return }
                    removeAttachment(room)
                    if drafts[room] == caption { drafts[room] = nil }
                    if replies[room] == reply { replies[room] = nil }
                    if let selected, draftKey(selected) == room { jump += 1 }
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
        action = #selector(openFile)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func openFile() {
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
        let action = media.isImage ? "View " : "Save "
        toolTip = action + media.name
        setAccessibilityLabel(action + media.name)
        imageScaling = .scaleNone
        imagePosition = .imageLeft
        image = NSImage(systemSymbolName: media.isImage ? "photo" : "arrow.down.circle", accessibilityDescription: nil)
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
