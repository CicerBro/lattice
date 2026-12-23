import LatticeKit
import SwiftUI

struct MessageChange: Identifiable {
    let post: Post
    let deleting: Bool
    var id: String { post.id }
}

extension Chat {
    func changeMessage(_ change: MessageChange, text: String) async throws {
        guard selected != nil, let event = change.post.eventID,
              let index = posts.firstIndex(where: { $0.eventID == event && $0.sender == user }),
              change.deleting || posts[index].editable else { throw Problem.noRoom }
        if preview {
            if change.deleting {
                let old = posts[index]
                posts[index] = Post(old.id, old.sender, old.name, "Message removed", old.date)
            } else {
                posts[index].text = text
                posts[index].mentions = Mention.ids(in: text)
                posts[index].edited = true
            }
            for i in posts.indices where posts[i].quote?.eventID == event {
                posts[i].quote = Quote(event, user, change.post.name, posts[index].text)
            }
            savePreviewHistory()
        } else if let active {
            if change.deleting { try await active.removeMessage(event) }
            else { try await active.editMessage(event, text: text) }
        } else { throw Problem.noRoom }
    }
}

struct MessageChangeSheet: View {
    let chat: Chat
    let change: MessageChange
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: String
    @ViewState private var saving = false
    @ViewState private var failed = false

    init(chat: Chat, change: MessageChange) {
        self.chat = chat
        self.change = change
        _draft = ViewState(initialValue: change.post.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(change.deleting ? "Remove message?" : "Edit message").font(.title2.bold())
            if change.deleting {
                Text("This removes the message for everyone in this room. You can’t undo this.")
                    .fixedSize(horizontal: false, vertical: true)
                Text(draft).lineLimit(4).foregroundStyle(.secondary)
            } else {
                TextEditor(text: $draft).font(.body).padding(8)
                    .scrollContentBackground(.hidden).frame(height: 112)
                    .background(Ink.canvas, in: RoundedRectangle(cornerRadius: 8))
            }
            if failed { Text("Couldn’t update the message. Check your connection and permissions.").foregroundStyle(.red) }
            HStack {
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if change.deleting {
                    Button("Remove", role: .destructive, action: submit)
                } else {
                    Button("Save", action: submit).keyboardShortcut(.defaultAction)
                        .disabled(draft == change.post.text || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(24).frame(width: 440).disabled(saving).interactiveDismissDisabled(saving)
    }

    private func submit() {
        saving = true
        Task {
            defer { saving = false }
            do { try await chat.changeMessage(change, text: draft); dismiss() }
            catch { failed = true }
        }
    }
}
