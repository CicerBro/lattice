import LatticeKit
import SwiftUI

struct ThreadBrowserButton: View {
    let chat: Chat
    let room: Channel
    @ViewState private var visible = false

    var body: some View {
        Button { visible.toggle() } label: {
            Image(systemName: "bubble.left.and.bubble.right")
                .foregroundStyle(chat.threadRoot == nil ? Color.primary : Ink.accent)
        }
        .help("Browse threads")
        .accessibilityLabel("Browse threads")
        .onChange(of: room.id) { visible = false }
        .popover(isPresented: $visible) {
            ThreadBrowser(chat: chat, room: room).id(room.id)
        }
    }
}

struct ThreadBrowser: View {
    let chat: Chat
    let room: Channel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var directory: ThreadDirectory?
    @ViewState private var items = [ThreadPreview]()
    @ViewState private var ended = false
    @ViewState private var failed = false
    @ViewState private var loading = true
    @ViewState private var page = 0

    private var rows: [ThreadPreview] {
        if chat.preview {
            return (chat.history[room.id] ?? []).filter { $0.threadCount > 0 }.map(ThreadPreview.init)
        }
        return items
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Threads").font(.headline)
                Text(room.title).lineLimit(1).foregroundStyle(Ink.secondary)
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close threads")
            }.padding(16)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { item in
                        Button {
                            dismiss()
                            if chat.selected == room.id { chat.openThread(root: item.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Avatar(pictures: chat.pictures, url: item.avatar, title: item.name, size: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).fontWeight(.semibold).lineLimit(1)
                                    Text(item.excerpt).lineLimit(2).foregroundStyle(Ink.secondary)
                                    Text(item.count == 1 ? "1 reply" : "\(item.count) replies")
                                        .foregroundStyle(Ink.accent)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(chat.threadRoot == item.id ? Ink.selected : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .pointerStyle(.link)
                        Divider()
                    }
                    if !chat.preview && loading {
                        ProgressView().controlSize(.small).padding(16)
                    } else if failed {
                        Text("Couldn’t load threads.").foregroundStyle(Ink.secondary).padding(.top, 16)
                        Button("Try again") { page += 1 }.padding(12)
                    } else if !chat.preview && !ended {
                        Button("Load more threads") { page += 1 }.padding(12)
                    } else if rows.isEmpty {
                        ContentUnavailableView("No threads yet", systemImage: "bubble.left.and.bubble.right",
                            description: Text("Right-click a message and choose Start thread."))
                            .padding(.top, 48)
                    }
                }
            }
        }
        .frame(width: 356, height: 368)
        .task(id: page) {
            guard let account = chat.account, !chat.preview else { return }
            loading = true
            failed = false
            defer { loading = false }
            do {
                let source = try directory ?? ThreadDirectory(account, room: room.id)
                directory = source
                let result = try await source.loadMore()
                guard !Task.isCancelled, chat.account === account else { return }
                items = result.items
                ended = result.end
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
