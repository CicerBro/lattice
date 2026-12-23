import AppKit
import LatticeKit

// Use a disposable pasteboard. Snapshot checks must never read the user's clipboard.
func checkMediaInputs() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let chat = Chat()
    defer { chat.clipboard.clear() }
    chat.demo()
    let key = chat.draftKey("general")
    board.setString("normal paste", forType: .string)
    guard !chat.pasteAttachment(board, room: key) else { exit(61) }
    board.clearContents()
    let fixture = NSImage(size: .init(width: 128, height: 64), flipped: false) { rect in
        NSColor.systemBlue.setFill()
        rect.fill()
        return true
    }
    guard let data = fixture.tiffRepresentation, board.setData(data, forType: .tiff),
          chat.pasteAttachment(board, room: key) else { exit(62) }
    chat.select("design")
    await chat.uploads[key]?.value
    guard let url = chat.files[key], chat.files["design"] == nil else { exit(63) }
    let file = Attachment(local: url)
    chat.openAttachment(file)
    guard chat.viewedImage?.file == file, let image = try? await file.displayImage(account: nil, limit: 32),
          image.width == 32, image.height == 16 else { exit(64) }
    chat.viewedImage = nil
    let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: copy) }
    do { try await file.save(to: copy, account: nil) } catch { exit(65) }
    chat.attach([copy], room: key)
    guard chat.files[key] == url else { exit(66) }
    chat.select("general")
    board.clearContents()
    guard board.writeObjects([copy as NSURL]), chat.pasteAttachment(board, room: key),
          chat.files[key]?.standardizedFileURL == copy.standardizedFileURL,
          !FileManager.default.fileExists(atPath: url.path) else { exit(67) }
    chat.removeAttachment(key)
    guard FileManager.default.fileExists(atPath: copy.path), chat.files[key] == nil else { exit(68) }
    print("PASS image paste, draft isolation, viewer downsampling, Save As, file selection and cleanup")
}
