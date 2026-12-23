import SwiftUI
import LatticeKit

@Observable final class Chat {
    var account: Account?
    var directory: DirectorySync?
    var active: Conversation?
    var rooms = [Channel]()
    var selected: String? {
        didSet {
            if oldValue != selected {
                generation = UUID()
                active = nil
                posts = []
                roomError = false
                loading = false
                historyEnd = false
            }
        }
    }
    var posts = [Post]()
    var drafts = [String: String]()
    var preview = false
    var busy = true
    var notice: String?
    var connection = "Connecting"
    var historyEnd = false
    var loading = false
    var roomError = false
    var retry = 0
    var filter = ""
    var pinnedOnly = false
    var pinned = Set<String>()
    var jump = 0
    var recoveryOpen = false
    var hasSavedSession = false
    var syncingFailed = false
    var current: Channel? { rooms.first { $0.id == selected } }
    var user: String { account?.credentials.user ?? "@robin:studio.local" }
    var joined: Bool { preview || account != nil }
    var filtered: [Channel] {
        rooms.filter { (!pinnedOnly || pinned.contains($0.id)) &&
            (filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter)) }
    }

    private let vault = Vault()
    private let root = URL.applicationSupportDirectory.appending(path: "Lattice")
    @ObservationIgnored private var syncing: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var history = [String: [Post]]()

    func restore() async {
        guard !joined else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do {
            if let saved = try await vault.load() {
                hasSavedSession = true
                begin(try await Account.restore(saved, root: root))
            }
        } catch {
            hasSavedSession = true
            notice = "Couldn’t open your saved session. Check Keychain access and try again."
        }
    }

    func login(_ server: String, _ username: String, _ password: String) async {
        busy = true
        notice = nil
        defer { busy = false }
        do {
            let client = try await Account.login(server, username: username, password: password, root: root)
            do { try await vault.save(client.credentials) }
            catch {
                try? await client.logout()
                try? await client.eraseLocalData()
                throw Problem.keychain
            }
            hasSavedSession = true
            begin(client)
        } catch Problem.invalidServer {
            notice = "Enter an HTTPS homeserver URL."
        } catch Problem.keychain {
            notice = "Allow Keychain access to save this session."
        } catch {
            notice = "Sign-in failed. Check the server URL and password. This build requires password login and Sliding Sync."
        }
    }

    func begin(_ client: Account) {
        account = client
        connection = "Connecting"
        syncingFailed = false
        syncing?.cancel()
        syncing = Task {
            do {
                let service = try await client.sync()
                guard !Task.isCancelled else { await service.stop(); return }
                directory = service
                for await update in service.updates {
                    guard !Task.isCancelled else { break }
                    switch update {
                    case .status(let status): connection = status
                    case .list(let edits):
                        rooms.apply(edits)
                        if current == nil { selected = rooms.first?.id }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                syncingFailed = true
                connection = "Sync stopped"
                notice = "Check your network and the server’s Sliding Sync support."
            }
        }
    }

    func end() async {
        busy = true
        defer { busy = false }
        if let account {
            await directory?.stop()
            do {
                try await account.logout()
            } catch {
                notice = "Couldn’t sign out on the server. Reconnect and try again."
                await directory?.start()
                return
            }
            do {
                try await vault.clear()
                hasSavedSession = false
                try await account.eraseLocalData()
            } catch { notice = "Signed out, but local cleanup failed. Check Keychain and Application Support." }
        }
        syncing?.cancel()
        generation = UUID()
        account = nil
        directory = nil
        active = nil
        preview = false
        rooms = []
        posts = []
        selected = nil
        history = [:]
        drafts = [:]
        pinned = []
        filter = ""
        pinnedOnly = false
    }

    func select(_ id: String) {
        selected = id
        notice = nil
        if preview { posts = history[id] ?? [] }
    }

    func watch(_ id: String) async {
        guard let account, let directory, id == selected else { return }
        let ticket = UUID()
        generation = ticket
        active = nil
        posts = []
        loading = false
        historyEnd = false
        roomError = false
        do {
            try await directory.subscribe(id)
            let timeline = try await account.open(id)
            guard !Task.isCancelled, generation == ticket else { return }
            active = timeline
            var slots = [Post?]()
            var initial = true
            for await batch in timeline.updates {
                guard !Task.isCancelled, generation == ticket else { return }
                slots.apply(batch)
                posts = slots.compactMap { $0 }
                if initial {
                    initial = false
                    if posts.count < 20 {
                        Task { [weak self] in
                            guard let self, self.generation == ticket else { return }
                            await self.older()
                        }
                    }
                }
            }
        } catch {
            guard !Task.isCancelled, generation == ticket else { return }
            roomError = true
        }
    }

    func older() async {
        guard !loading, !historyEnd, let id = selected else { return }
        if preview {
            let anchor = posts.first?.date ?? Date()
            posts.insert(contentsOf: Sample.earlier(anchor), at: 0)
            history[id] = posts
            return
        }
        guard let active else { return }
        loading = true
        defer { if active === self.active { loading = false } }
        do {
            let end = try await active.older()
            if active === self.active { historyEnd = end }
        } catch { if active === self.active { notice = "Couldn’t load older messages. Try again." } }
    }

    func send(_ id: String) {
        guard selected == id, let text = drafts[id],
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              preview || active != nil else { return }
        drafts[id] = nil
        jump += 1
        if preview {
            posts.append(Post(UUID().uuidString, user, "Robin", text, Date()))
            history[id] = posts
        } else if let active, let account {
            Task {
                do { try await active.send(text) }
                catch {
                    guard account === self.account else { return }
                    notice = "Couldn’t queue the message. Your draft was restored."
                    drafts[id] = text + (drafts[id].map { "\n" + $0 } ?? "")
                }
            }
        }
    }

    func demo() {
        busy = false
        preview = true
        notice = nil
        connection = "Local preview"
        rooms = Sample.rooms
        pinned = ["general", "design"]
        for room in rooms { history[room.id] = Sample.messages(room) }
        select("general")
    }
}

enum Sample {
    static let rooms = [
        Channel("general", "general", "Studio chat, updates and good ideas"),
        Channel("announcements", "announcements", "A few things worth sharing"),
        Channel("design", "design", "Works in progress"),
        Channel("development", "development", "Builds and releases"),
        Channel("feedback", "feedback", "What did we miss?"),
        Channel("photography", "photography", "Out in the world"),
        Channel("music", "music", "On repeat"),
        Channel("weekend", "weekend", "Off the clock")
    ]
    static func messages(_ room: Channel) -> [Post] {
        let lines = room.id == "general" ? [
            ("Mira", "Morning! Is anyone else in the studio today?"),
            ("Theo", "I’ll be in around ten. I have the prints from yesterday."),
            ("Theo", "The blue came out so well on the matte paper."),
            ("Jules", "Save me one of the night shots please 🌙"),
            ("Robin", "I’m at the big table by the windows. There’s a stack of envelopes here too."),
            ("Mira", "Perfect. Did we settle on a cover?"),
            ("Jules", "I put the last two versions in #design. My vote is the harbour at dusk."),
            ("Theo", "Same here. The reflections look like little brush strokes."),
            ("Mira", "Harbour it is! I’ll let the printer know."),
            ("Mira", "Coffee before we start?"),
            ("Robin", "Yes please! ☕️")
        ] : [("Mira", "Welcome to #\(room.title)!"), ("Jules", room.topic + " 🎈")]
        return lines.enumerated().map { index, pair in
            Post(room.id + String(index), pair.0.lowercased(), pair.0, pair.1,
                 Date().addingTimeInterval(Double(index - lines.count) * 120))
        }
    }

    static func earlier(_ anchor: Date) -> [Post] {
        (1...40).reversed().map { n in
            let name = ["Mira", "Jules", "Theo"][n % 3]
            return Post(UUID().uuidString, name.lowercased(), name,
                        "Studio journal · Entry \(n)\n\(rooms[n % rooms.count].topic)",
                        anchor.addingTimeInterval(-Double(n) * 300))
        }
    }
}
