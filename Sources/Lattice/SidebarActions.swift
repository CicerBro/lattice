import SwiftUI
import LatticeKit

enum SidebarTarget: Hashable, Codable {
    case room(String)
    case space(String)

    func rooms(in graph: SpaceGraph) -> Set<String> {
        switch self {
        case .room(let id): [id]
        case .space(let id): graph.rooms(in: id)
        }
    }
}

// These are local notification overrides. Never replace a user's Matrix push rules
// or depend on Lattice running at the moment a timed mute expires.
@Observable final class NotificationMutes {
    private var deadlines = [SidebarTarget: Date]()
    private var inherited = [String: String]()
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored var graph = SpaceGraph([]) {
        didSet { updateMembership() }
    }

    deinit { expiry?.cancel() }

    func load(from file: URL) throws {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        deadlines = try JSONDecoder().decode([SidebarTarget: Date].self, from: Data(contentsOf: file))
        refresh()
    }

    func set(_ target: SidebarTarget, until: Date?) throws {
        deadlines[target] = until
        refresh()
        if let file { try JSONEncoder().encode(deadlines).write(to: file, options: .atomic) }
    }

    func deadline(_ target: SidebarTarget) -> Date? {
        guard let date = deadlines[target], date > .now else { return nil }
        return date
    }

    func mutingSpace(for room: String) -> String? {
        guard let id = inherited[room], deadline(.space(id)) != nil else { return nil }
        return id
    }

    func contains(_ room: String) -> Bool {
        deadline(.room(room)) != nil || mutingSpace(for: room) != nil
    }

    private func updateMembership() {
        // Keep the longest override when a room belongs to several muted Spaces.
        var sources = [String: String]()
        for (target, _) in deadlines.sorted(by: { $0.value < $1.value }) {
            guard case .space(let id) = target else { continue }
            for room in graph.rooms(in: id) { sources[room] = id }
        }
        inherited = sources
    }

    private func refresh() {
        expiry?.cancel()
        let now = Date()
        deadlines = deadlines.filter { $0.value > now }
        updateMembership()
        guard let next = deadlines.values.min(), next != .distantFuture else { return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(next.timeIntervalSinceNow)) } catch { return }
            self?.refresh()
        }
    }
}

extension Chat {
    func markAsRead(_ target: SidebarTarget, share: Bool) {
        let ids = target.rooms(in: graph)
        if preview {
            for i in rooms.indices where ids.contains(rooms[i].id) {
                rooms[i].clearUnread()
            }
            return
        }
        guard let account, !ids.isEmpty, readTasks[target] == nil else { return }
        readTasks[target] = Task {
            let failures = await account.markAsRead(ids, share: share)
            guard !Task.isCancelled, self.account === account else { return }
            readTasks[target] = nil
            if failures > 0 {
                notice = failures == 1 ? "Couldn’t mark one room as read." : "Couldn’t mark \(failures) rooms as read."
            }
        }
    }

    func mute(_ target: SidebarTarget, until: Date?) {
        do { try mutes.set(target, until: until) }
        catch { notice = "Couldn’t save notification settings on this Mac." }
    }
}

extension Channel {
    mutating func clearUnread() {
        unread = 0
        unreadNotifications = 0
        mentions = 0
        markedUnread = false
    }
}

struct OpenRoomInNewTab: View {
    let chat: Chat
    let id: String

    var body: some View {
        if !chat.tabIDs.contains(id) {
            Button("Open in New Tab", systemImage: "plus.square.on.square") {
                if chat.switchingRooms {
                    chat.switchingRooms = false
                    chat.filter = ""
                }
                chat.select(id, inNewTab: true)
            }
        }
    }
}

struct SidebarMenu: View {
    let chat: Chat
    let target: SidebarTarget
    @Environment(Preferences.self) private var preferences

    var body: some View {
        if case .room(let id) = target { OpenRoomInNewTab(chat: chat, id: id) }
        Button("Mark as Read", systemImage: "checkmark") {
            chat.markAsRead(target, share: preferences.publicReceipts)
        }.disabled(chat.readTasks[target] != nil)
        Divider()
        if let until = chat.mutes.deadline(target) {
            if until != .distantFuture {
                Text("Muted until \(until.formatted(date: .abbreviated, time: .shortened))")
            }
            Button("Unmute", systemImage: "bell") { chat.mute(target, until: nil) }
        }
        if case .room(let room) = target, let id = chat.mutes.mutingSpace(for: room),
           let space = chat.spaces.first(where: { $0.id == id }) {
            Text("Muted by \(space.title)")
        }
        Menu("Mute Notifications", systemImage: "bell.slash") {
            Text("On this Mac")
            ForEach([15, 30, 60], id: \.self) { minutes in
                Button("\(minutes) Minutes") { chat.mute(target, until: .now.addingTimeInterval(Double(minutes * 60))) }
            }
            Button("1 Day") { chat.mute(target, until: .now.addingTimeInterval(86_400)) }
            Divider()
            Button("Forever") { chat.mute(target, until: .distantFuture) }
        }
    }
}
