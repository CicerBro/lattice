import LatticeKit
import SwiftUI

@Observable final class ComposerCompletion {
    @ObservationIgnored weak var editor: Composer.Input?
    private(set) var query: Mention.Query?
    var matches: [Person] = []
    var selected = 0

    func update(_ query: Mention.Query?) {
        guard query != self.query else { return }
        self.query = query
        matches = []
        selected = 0
    }

    func handle(_ event: NSEvent) -> Bool {
        guard query != nil else { return false }
        switch event.keyCode {
        case 53:
            update(nil)
            return true
        case 123, 124:
            update(nil)
            return false
        default: break
        }
        guard matches.indices.contains(selected),
              event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty
        else { return false }
        switch event.keyCode {
        case 125: selected = (selected + 1) % matches.count
        case 126: selected = (selected + matches.count - 1) % matches.count
        case 36, 76, 48: insert(matches[selected])
        default: return false
        }
        return true
    }

    func insert(_ person: Person) {
        guard let editor, let query,
              Mention.query(in: editor.string, selection: editor.selectedRange()) == query
        else { update(nil); return }
        update(nil)
        editor.window?.makeFirstResponder(editor)
        editor.insertText(person.id + " ", replacementRange: query.range)
    }

    @concurrent nonisolated static func suggestions(for filter: String, in people: [Person]) async -> [Person] {
        if filter.isEmpty { return Array(people.prefix(6)) }
        let query = filter.localizedLowercase
        var prefixes: [Person] = []
        var others: [Person] = []
        for person in people {
            if Task.isCancelled { return [] }
            // Matching the server would include everyone on matrix.org for “@m”.
            let local = person.id.dropFirst().prefix(while: { $0 != ":" }).lowercased()
            let name = person.name == person.id ? local : person.name.localizedLowercase
            if name.hasPrefix(query) || local.hasPrefix(query) {
                prefixes.append(person)
                if prefixes.count == 6 { return prefixes }
            } else if others.count < 6, name.contains(query) || local.contains(query) {
                others.append(person)
            }
        }
        return prefixes + others.prefix(6 - prefixes.count)
    }
}

struct InteractiveComposer: View {
    let chat: Chat
    let roomID: String
    let replyID: String?
    let file: URL?
    @Binding var text: String
    let placeholder: String
    let send: () -> Void
    @Environment(Preferences.self) private var preferences
    @ViewState private var completion = ComposerCompletion()
    @ViewState private var showingEmoji = false

    var body: some View {
        HStack(spacing: 8) {
            Composer(chat: chat, completion: completion, shareTyping: preferences.shareTyping && chat.threadRoot == nil,
                     roomID: roomID, replyID: replyID, file: file, text: $text, placeholder: placeholder, send: send)
            Button {
                completion.update(nil)
                showingEmoji.toggle()
            } label: {
                Image(systemName: "face.smiling").font(.system(size: 20)).frame(width: 28, height: 32)
            }
            .accessibilityLabel("Insert emoji").help("Insert emoji").buttonStyle(.plain)
            .foregroundStyle(Ink.secondary)
            .popover(isPresented: $showingEmoji, arrowEdge: .top) {
                EmojiPicker { value in
                    showingEmoji = false
                    guard let editor = completion.editor, editor.owner?.roomID == roomID else { return }
                    editor.window?.makeFirstResponder(editor)
                    editor.insertText(value, replacementRange: editor.selectedRange())
                }
            }
        }
        .onChange(of: roomID) {
            showingEmoji = false
            completion.update(nil)
        }
        .onChange(of: text) {
            if text.isEmpty { completion.update(nil) }
        }
        .overlay(alignment: .bottomLeading) {
            if let query = completion.query {
                suggestions(query)
                    .padding(.bottom, 56)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private struct Search: Equatable {
        let query: Mention.Query
        let room: String
        let revision: Int
    }

    private func suggestions(_ query: Mention.Query) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if completion.matches.isEmpty {
                if chat.members.failed {
                    Button("Retry loading members") { chat.members.load() }
                } else {
                    Text(chat.members.loading ? "Loading members…" : "No matching members")
                        .foregroundStyle(Ink.secondary)
                }
            }
            ForEach(Array(completion.matches.enumerated()), id: \.element.id) { i, person in
                Button {
                    completion.insert(person)
                } label: {
                    HStack(spacing: 8) {
                        Avatar(pictures: chat.pictures, url: person.avatar, title: person.name, size: 24)
                        Text(person.name).fontWeight(.medium)
                        Text(person.id).foregroundStyle(Ink.secondary).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 8).frame(height: 36)
                    .background(i == completion.selected ? Ink.selected : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).pointerStyle(.link)
                    .onHover { if $0 { completion.selected = i } }
            }
        }
        .padding(8)
        .frame(maxWidth: 420, alignment: .leading)
        .background(Ink.box, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.edge))
        .task(id: Search(query: query, room: roomID, revision: chat.members.revision)) {
            chat.members.load()
            let results = await ComposerCompletion.suggestions(for: query.filter, in: chat.members.people)
            guard !Task.isCancelled, completion.query == query else { return }
            completion.selected = 0
            completion.matches = results
        }
    }
}
