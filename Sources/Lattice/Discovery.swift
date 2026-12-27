import LatticeKit
import SwiftUI

struct Discovery: View {
    let chat: Chat
    let join: (PublicRoom) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var spaces = false
    @ViewState private var query = ""
    @ViewState private var request = Request()
    @ViewState private var rooms = [PublicRoom]()
    @ViewState private var next: String?
    @ViewState private var loading = false
    @ViewState private var failed = false
    @FocusState private var focused: Bool

    private struct Request: Hashable {
        var term = ""
        var spaces = false
        var pages = [String]()
        let id = UUID()
    }

    init(chat: Chat, spaces: Bool, join: @escaping (PublicRoom) -> Void) {
        self.chat = chat
        self.join = join
        _spaces = ViewState(initialValue: spaces)
        _request = ViewState(initialValue: Request(spaces: spaces))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                TextField("Search the public directory", text: $query)
                    .textFieldStyle(.roundedBorder).focused($focused)
                    .onSubmit(search)
                Button("Search", action: search)
            }
            HStack {
                Picker("Show", selection: $spaces) {
                    Text("Rooms").tag(false)
                    Text("Spaces").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 176)
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                if !request.pages.isEmpty || next != nil {
                    Button {
                        request.pages.removeLast()
                    } label: { Image(systemName: "chevron.left") }
                    .disabled(request.pages.isEmpty || loading).accessibilityLabel("Previous results")
                    Button {
                        if let next { request.pages.append(next) }
                    } label: { Image(systemName: "chevron.right") }
                    .disabled(next == nil || loading).accessibilityLabel("Next results")
                }
            }
            Group {
                if failed {
                    ContentUnavailableView("Directory unavailable", systemImage: "network.slash",
                                           description: Text("Check your connection or join by address instead."))
                } else if rooms.isEmpty && !loading {
                    ContentUnavailableView(spaces ? "No public Spaces found" : "No public rooms found",
                                           systemImage: "magnifyingglass")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(rooms) { room in row(room) }
                        }.padding(.trailing, 12)
                    }.id(request)
                }
            }
            .frame(height: 252)
        }
        .onAppear { focused = true }
        .onChange(of: spaces) { _, _ in search() }
        .task(id: request) { await load(request) }
    }

    private func search() {
        request = Request(term: query.trimmingCharacters(in: .whitespacesAndNewlines), spaces: spaces)
    }

    private func row(_ room: PublicRoom) -> some View {
        let joined = chat.rooms.contains { $0.id == room.id } || chat.spaces.contains { $0.id == room.id }
        return HStack(spacing: 12) {
            Avatar(pictures: chat.pictures, url: room.avatar, title: room.title, size: 36, round: !room.isSpace)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(room.title).fontWeight(.semibold).lineLimit(1)
                    if let members = room.members {
                        Label(members.formatted(), systemImage: "person.2")
                            .font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                }
                Text(room.alias ?? room.id).font(.caption).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary).help(room.id)
                if let topic = room.topic, !topic.isEmpty {
                    Text(topic).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            Button(joined ? "Open" : "Join") {
                if joined {
                    chat.openWhenJoined(room.id)
                    dismiss()
                } else {
                    join(room)
                }
            }.accessibilityLabel("\(joined ? "Open" : "Join") \(room.title)")
        }
    }

    private func load(_ search: Request) async {
        guard search == request else { return }
        loading = true
        failed = false
        rooms = []
        next = nil
        defer { if search == request { loading = false } }
        if chat.preview {
            let names = search.spaces ? ["Studio", "Art Collective", "Urban Gardeners"] :
                                        ["general", "book-club", "landscapes", "swift"]
            rooms = names.enumerated().map { index, name in
                let slug = name.lowercased().replacingOccurrences(of: " ", with: "-")
                return PublicRoom(slug, name: name, members: (index + 2) * 17, isSpace: search.spaces)
            }.filter { search.term.isEmpty || $0.title.localizedCaseInsensitiveContains(search.term) }
        } else if let account = chat.account {
            do {
                let page = try await account.publicRooms(term: search.term, spaces: search.spaces,
                                                         since: search.pages.last)
                guard !Task.isCancelled, search == request, chat.account === account else { return }
                rooms = page.rooms
                if let token = page.next, !search.pages.contains(token) { next = token }
            } catch {
                if !Task.isCancelled && search == request { failed = true }
            }
        }
    }
}
