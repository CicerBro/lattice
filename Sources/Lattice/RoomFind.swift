import LatticeKit
import SwiftUI

@Observable final class RoomFind {
    var query = ""
    var revision = 0
    private(set) var matches = [String]()
    private(set) var current: String?
    var index: Int { matches.firstIndex(of: current ?? "") ?? 0 }

    func update(_ posts: [Post]) async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = await Self.search(term, posts: posts)
        guard !Task.isCancelled else { return }
        matches = found
        if !found.contains(current ?? "") { current = found.first }
    }

    @concurrent nonisolated static func search(_ term: String, posts: [Post]) async -> [String] {
        guard !term.isEmpty else { return [] }
        var result = [String]()
        for post in posts.reversed() {
            if Task.isCancelled { return [] }
            guard !post.readMarker, !post.needsKeys, post.eventID != nil else { continue }
            if post.text.localizedCaseInsensitiveContains(term) || post.name.localizedCaseInsensitiveContains(term) {
                result.append(post.id)
            }
        }
        return result
    }

    func move(_ step: Int) {
        guard !matches.isEmpty else { return }
        current = matches[(index + matches.count + step) % matches.count]
    }
}

struct FindBar: View {
    let chat: Chat
    @Bindable var find: RoomFind
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ink.secondary)
            TextField("Find in loaded messages", text: $find.query)
                .textFieldStyle(.plain).focused($focused)
                .onSubmit { find.move(1) }
            if !find.query.isEmpty {
                Text(find.matches.isEmpty ? "No matches" : "\(find.index + 1) of \(find.matches.count)")
                    .foregroundStyle(Ink.secondary).monospacedDigit()
            }
            Button { find.move(1) } label: { Image(systemName: "chevron.up") }
                .help("Older match").disabled(find.matches.count < 2)
            Button { find.move(-1) } label: { Image(systemName: "chevron.down") }
                .help("Newer match").disabled(find.matches.count < 2)
            if !chat.historyEnd {
                Button(chat.loading ? "Loading…" : "Load older") { Task { await chat.older() } }
                    .disabled(chat.loading).foregroundStyle(Ink.accent)
            }
            Button { chat.find = nil } label: { Image(systemName: "xmark.circle.fill") }
                .keyboardShortcut(.cancelAction).accessibilityLabel("Close search")
        }
        .buttonStyle(.plain).padding(.horizontal, 16).frame(height: 40).background(Ink.box)
        .onAppear { focused = true }
        .task(id: "\(find.revision)/\(find.query)") {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            await find.update(chat.posts)
        }
    }
}
