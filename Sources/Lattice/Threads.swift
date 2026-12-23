import LatticeKit
import SwiftUI

struct ThreadHeader: View {
    let chat: Chat

    var body: some View {
        HStack(spacing: 12) {
            Button { chat.closeThread() } label: {
                Label("Back to room", systemImage: "chevron.left")
            }
            .keyboardShortcut("[", modifiers: .command)
            .buttonStyle(.plain)
            .foregroundStyle(Ink.accent)
            .pointerStyle(.link)
            Divider().frame(height: 16)
            Label("Thread", systemImage: "bubble.left.and.bubble.right")
                .fontWeight(.semibold)
            if let root = chat.posts.first(where: { $0.eventID == chat.threadRoot }) {
                Text(root.reference?.excerpt ?? root.text)
                    .foregroundStyle(Ink.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(Ink.box)
    }
}

extension Chat {
    func closeThread() {
        guard let selected, threadRoot != nil else { return }
        select(selected)
    }

    /// The composer, file picker, reply state and scroll anchors share one scope.
    func draftKey(_ room: String) -> String {
        Self.timelineKey(room: room, thread: threadRoot)
    }

    private static func timelineKey(room: String, thread: String?) -> String {
        guard let thread else { return room }
        return room + "\u{0}" + thread
    }

    static func timelineLocation(_ key: String) -> (room: String, thread: String?) {
        guard let split = key.firstIndex(of: "\u{0}") else { return (key, nil) }
        return (String(key[..<split]), String(key[key.index(after: split)...]))
    }

    func appendPreview(_ message: Post, key: String) {
        guard let selected, preview, draftKey(selected) == key else { return }
        var message = message
        message.threadRoot = threadRoot
        posts.append(message)
        savePreviewHistory()
    }

    func savePreviewHistory() {
        guard let selected, preview else { return }
        guard let threadRoot else {
            history[selected] = posts
            return
        }
        // Keep only one copy of the root so edits and reactions stay in sync.
        guard let i = history[selected]?.firstIndex(where: { $0.eventID == threadRoot }),
              var root = posts.first else { return }
        let replies = Array(posts.dropFirst())
        history[draftKey(selected)] = replies
        root.threadCount = replies.count
        history[selected]?[i] = root
    }

    func seedPreviewThread() {
        guard let i = history["general"]?.firstIndex(where: { $0.eventID == "general8" }),
              let root = history["general"]?[i] else { return }
        let replies = [("jules", "Jules", "I’ll send the cover over at noon."),
                       ("theo", "Theo", "Can you include a copy with the crop marks?")]
        history[Self.timelineKey(room: "general", thread: root.eventID)] = replies.enumerated().map { n, line in
            let id = "studio-reply-\(n)"
            var reply = Post(id, line.0, line.1, line.2, root.date.addingTimeInterval(Double(n + 1) * 60),
                             eventID: id)
            reply.avatar = line.0
            reply.threadRoot = root.eventID
            return reply
        }
        history["general"]?[i].threadCount = replies.count
    }
}
