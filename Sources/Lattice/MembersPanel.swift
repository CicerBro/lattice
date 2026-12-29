import SwiftUI
import LatticeKit

extension Chat {
    // This Mac can be connected even when the homeserver doesn't track presence.
    var localPresence: Presence? {
        switch connection {
        case "Connected": .online
        case "Offline", "Sync stopped": .offline
        default: nil
        }
    }

    func memberPresence(for id: String, reported: Presence?) -> Presence? {
        guard let account else { return reported }
        if id == account.credentials.user { return localPresence }
        return localPresence == .online ? reported : nil
    }
}

struct MembersPanel: View {
    let chat: Chat
    @Environment(\.appearsActive) private var active
    @ViewState private var filter = ""
    @ViewState private var refresh = 0
    @ViewState private var filtered = [Person]()

    private struct Search: Equatable {
        let members: ObjectIdentifier
        let revision: Int
        let text: String
    }

    @concurrent nonisolated private static func matching(_ text: String, in people: [Person]) async -> [Person] {
        var matches = [Person]()
        for person in people {
            if Task.isCancelled { return [] }
            if person.name.localizedCaseInsensitiveContains(text) || person.id.localizedCaseInsensitiveContains(text) {
                matches.append(person)
            }
        }
        return matches
    }

    var body: some View {
        let members = chat.members
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Members").font(.system(size: 15, weight: .semibold, design: .rounded))
                if !members.loading {
                    Text("\(members.people.count)").foregroundStyle(Ink.secondary).monospacedDigit()
                }
                Spacer()
                Button { refresh += 1 } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.plain)
                    .help("Refresh presence").accessibilityLabel("Refresh presence")
                    .disabled(members.people.isEmpty)
            }
            .padding(.horizontal, 16).frame(height: 44)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                TextField("Find a member", text: $filter).textFieldStyle(.plain)
                if !filter.isEmpty {
                    Button { filter = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear member filter")
                }
            }
            .foregroundStyle(Ink.secondary).padding(.horizontal, 8).frame(height: 32)
            .background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 12).padding(.bottom, 8)
            if members.loading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding()
            } else if members.failed {
                Button("Retry loading members") { members.load() }
                    .frame(maxWidth: .infinity).padding()
            }
            let matches = filter.isEmpty ? members.people : filtered
            if matches.isEmpty && !members.loading && !members.failed {
                Text(filter.isEmpty ? "No members to show" : "No matches")
                    .foregroundStyle(Ink.secondary).padding(16)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(matches) { person in
                        MemberRow(person: person, chat: chat, refresh: refresh)
                    }
                }.padding(.horizontal, 8)
            }.id(ObjectIdentifier(members))
        }
        .frame(width: 232).frame(maxHeight: .infinity, alignment: .top)
        .background(Ink.rail)
        .task(id: ObjectIdentifier(members)) {
            filter = ""
            members.load()
        }
        .task(id: active && chat.localPresence == .online) {
            guard active, chat.localPresence == .online else { return }
            while !Task.isCancelled {
                refresh += 1
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
        .task(id: Search(members: ObjectIdentifier(members), revision: members.revision, text: filter)) {
            guard !filter.isEmpty else { filtered = []; return }
            let result = await Self.matching(filter, in: members.people)
            if !Task.isCancelled { filtered = result }
        }
    }
}

private struct MemberRow: View {
    let person: Person
    let chat: Chat
    let refresh: Int
    @ViewState private var presence: Presence?
    @ViewState private var showCard = false
    @ViewState private var hovered = false

    private var status: (name: String, color: Color)? {
        switch chat.memberPresence(for: person.id, reported: presence) {
        case .online: ("Online", .green)
        case .away: ("Away", .orange)
        case .recentlyActive: ("Active recently", Ink.secondary)
        case .offline: ("Offline", Ink.secondary)
        case nil: nil
        }
    }

    var body: some View {
        Button { showCard = true } label: {
            HStack(spacing: 12) {
                Avatar(pictures: chat.pictures, url: person.avatar, title: person.name, size: 32)
                    .overlay(alignment: .bottomTrailing) {
                        if let status {
                            Circle().fill(status.color).frame(width: 12, height: 12)
                                .overlay(Circle().strokeBorder(Ink.rail, lineWidth: 2))
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name).font(.system(size: 15, weight: .medium, design: .rounded))
                    Text(status?.name ?? person.id)
                        .font(.system(size: 12)).foregroundStyle(Ink.secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 48)
            .background(hovered ? Ink.selected : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointerStyle(.link).help(person.id)
        .onHover { hovered = $0 }
        .popover(isPresented: $showCard, arrowEdge: .leading) {
            SenderCard(name: person.name, id: person.id, avatar: person.avatar, pictures: chat.pictures)
        }
        .task(id: chat.localPresence == .online ? refresh : nil) {
            guard let account = chat.account else {
                presence = person.avatar == "theo" ? .away : person.avatar == "mira" ? .offline : .online
                return
            }
            guard person.id != account.credentials.user else { return }
            guard chat.localPresence == .online else { presence = nil; return }
            // Avoid requests for rows the user scrolls past. Some homeservers
            // don't expose presence. Show the Matrix ID in that case.
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let state = try? await account.presence(of: person.id)
            if !Task.isCancelled { presence = state }
        }
    }
}
