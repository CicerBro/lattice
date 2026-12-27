import SwiftUI
import LatticeKit

/// One room owns typing events and the roster shared by mentions, read receipts and the sidebar.
@Observable final class RoomMembers {
    private(set) var people = [Person]()
    private var byID = [String: Person]()
    private(set) var revision = 0
    private(set) var loading = false
    private(set) var failed = false
    private(set) var typists = [String]()

    private let account: Account?
    private let room: String?
    @ObservationIgnored private var roster: Task<Void, Never>?
    @ObservationIgnored private var incoming: Task<Void, Never>?
    @ObservationIgnored private var idle: Task<Void, Never>?
    @ObservationIgnored private var outgoing: Task<Void, Never>?
    @ObservationIgnored private var lastNotice: ContinuousClock.Instant?

    init(account: Account? = nil, room: String? = nil, preview: Bool = false) {
        self.account = account
        self.room = room
        guard let room else { return }
        if preview {
            var sample = [
                Person("@mira:studio.local", "Mira", avatar: "mira"),
                Person("@robin:studio.local", "Robin", avatar: "@robin:studio.local")
            ]
            if room != "mira-direct" {
                sample += [
                    Person("@jules:studio.local", "Jules", avatar: "jules"),
                    Person("@theo:studio.local", "Theo", avatar: "theo")
                ]
            }
            setPeople(sample)
            if room == "design" { typists = ["@jules:studio.local"] }
        } else if let account {
            incoming = Task { [weak self] in
                guard !Task.isCancelled, let events = try? account.typingUpdates(in: room) else { return }
                for await users in events {
                    guard !Task.isCancelled else { return }
                    self?.typists = users
                }
            }
        }
    }

    private func setPeople(_ roster: [Person]) {
        people = roster
        byID = Dictionary(roster.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
    }

    func person(_ id: String) -> Person {
        byID[id] ?? Person(id, nil, avatar: nil)
    }

    func stop() {
        incoming?.cancel()
        roster?.cancel()
        typing(false)
    }

    func load() {
        guard roster == nil, let account, let room else { return }
        loading = true
        failed = false
        roster = Task { [weak self] in
            do {
                let updates = try account.memberChanges(in: room)
                var initial = true
                for await _ in updates {
                    try Task.checkCancellation()
                    let people = try await account.members(in: room, sync: initial)
                    try Task.checkCancellation()
                    initial = false
                    self?.loading = false
                    if self?.people != people {
                        self?.setPeople(people)
                        self?.revision += 1
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.failed = true
                self?.loading = false
                self?.roster = nil
            }
        }
    }

    // Stop after a pause. A long typing session periodically renews the notice.
    // Send in order so a slow request can't race the subsequent stop.
    func typing(_ active: Bool) {
        guard let account, let room else { return }
        idle?.cancel()
        if active {
            idle = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                self?.typing(false)
            }
            if let lastNotice, lastNotice.duration(to: .now) < .seconds(5) { return }
            lastNotice = .now
        } else {
            guard lastNotice != nil else { return }
            lastNotice = nil
        }
        let previous = outgoing
        outgoing = Task {
            await previous?.value
            try? await account.setTyping(active, in: room)
        }
    }
}

struct TypingLine: View {
    let chat: Chat
    private func name(_ id: String) -> String {
        if let person = chat.members.people.first(where: { $0.id == id }) { return person.name }
        return chat.posts.last(where: { $0.sender == id })?.name ?? id
    }

    var body: some View {
        let ids = chat.members.typists
        if let first = ids.first {
            let names = ids.count > 2 ? "Several people" :
                ids.count == 2 ? "\(name(first)) and \(name(ids[1]))" : name(first)
            HStack(spacing: 8) {
                Image(systemName: "ellipsis")
                Text("\(Text(names).fontWeight(.semibold)) \(ids.count > 1 ? "are typing…" : "is typing…")").lineLimit(1)
            }
            .font(.system(size: 12, design: .rounded)).foregroundStyle(Ink.secondary)
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading).padding(.horizontal, 16)
        }
    }
}
