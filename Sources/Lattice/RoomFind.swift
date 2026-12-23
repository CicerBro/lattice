import LatticeKit
import SwiftUI

extension Chat {
    // Use the active SDK timeline so encrypted history stays searchable locally.
    // The limit also bounds reply navigation and scroll restoration on long histories.
    func loadHistory(untilMatches condition: ([Post]) async -> Bool) async -> Bool {
        guard let id = selected else { return false }
        let source = active
        let thread = threadRoot
        func valid() -> Bool {
            !Task.isCancelled && selected == id && threadRoot == thread && active === source
        }
        guard valid() else { return false }
        if await condition(posts) { return valid() }
        for _ in 0..<5 {
            guard valid(), !historyEnd else { break }
            let previous = posts.first?.id
            guard await older(), valid() else { return false }
            // The listener's edits can arrive just after paginateBackwards returns.
            if posts.first?.id == previous, !preview {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard valid() else { return false }
            if await condition(posts) { return valid() }
        }
        return false
    }
}

@Observable final class RoomFind {
    var query = "" {
        didSet {
            request = nil
            searchedOlder = false
        }
    }
    var revision = 0
    var request: UUID?
    private(set) var searchedOlder = false
    private(set) var matches = [String]()
    private(set) var current: String?
    var index: Int { matches.firstIndex(of: current ?? "") ?? 0 }
    var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    func update(_ posts: [Post]) async {
        let found = await Self.search(term, posts: posts)
        guard !Task.isCancelled else { return }
        matches = found
        if !found.contains(current ?? "") { current = found.first }
    }

    func searchOlder(in chat: Chat) async {
        guard let request, !term.isEmpty else { return }
        defer { if self.request == request { self.request = nil } }
        let text = term
        let existing = Set(chat.posts.map(\.id))
        var hit: String?
        _ = await chat.loadHistory { posts in
            guard chat.find === self, self.request == request else { return true }
            // Look only at the prepended rows, ignoring incoming live messages.
            let prefix = posts.prefix { !existing.contains($0.id) }
            hit = await Self.search(text, posts: Array(prefix)).first
            return hit != nil
        }
        guard !Task.isCancelled, self.request == request, chat.find === self else { return }
        searchedOlder = true
        await update(chat.posts)
        guard !Task.isCancelled, self.request == request, let hit, matches.contains(hit) else { return }
        current = hit
    }

    @concurrent nonisolated static func search(_ term: String, posts: [Post]) async -> [String] {
        guard !term.isEmpty else { return [] }
        var result = [String]()
        for post in posts.reversed() {
            if Task.isCancelled { return [] }
            guard !post.readMarker, !post.needsKeys, post.eventID != nil else { continue }
            if (post.formatting?.string ?? post.text).localizedCaseInsensitiveContains(term)
                || post.name.localizedCaseInsensitiveContains(term)
                || post.sender.localizedCaseInsensitiveContains(term) {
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
            TextField("Find messages or senders", text: $find.query)
                .textFieldStyle(.plain).focused($focused)
                .onSubmit {
                    if canSearch && find.index + 1 >= find.matches.count { find.request = UUID() }
                    else { find.move(1) }
                }
            if !find.term.isEmpty {
                Text(summary).foregroundStyle(Ink.secondary).monospacedDigit().lineLimit(1)
            }
            Button { find.move(1) } label: { Image(systemName: "chevron.up") }
                .help("Older match").disabled(find.matches.count < 2)
            Button { find.move(-1) } label: { Image(systemName: "chevron.down") }
                .help("Newer match").disabled(find.matches.count < 2)
            if find.request != nil {
                ProgressView().controlSize(.small)
                Button("Stop") { find.request = nil }.foregroundStyle(Ink.accent)
            } else if !chat.historyEnd {
                Button("Search older") { find.request = UUID() }
                    .disabled(!canSearch).foregroundStyle(Ink.accent)
                    .help("Search up to five more pages on this Mac")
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
        .task(id: find.request) { await find.searchOlder(in: chat) }
    }

    private var canSearch: Bool {
        !find.term.isEmpty && !chat.historyEnd && !chat.loading && find.request == nil
    }

    private var summary: String {
        if !find.matches.isEmpty { return "\(find.index + 1) of \(find.matches.count)" }
        if chat.historyEnd { return "No matches" }
        return find.searchedOlder ? "No matches so far" : "No local matches"
    }
}
