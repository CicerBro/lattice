import SwiftUI
import LatticeKit

@Observable final class Chat {
    var account: Account?
    var verification = Verification()
    var pictures = Pictures()
    var change: MessageChange?
    var profile: String?
    var directory: DirectorySync?
    var active: Conversation?
    var graph = SpaceGraph([])
    var spaces = [Community]() { didSet { graph = SpaceGraph(spaces) } }
    var spaceID: String?
    var space: Community? { spaces.first { $0.id == spaceID } }
    var rooms = [Channel]()
    var invitations = [Channel]()
    var hub: RoomTask?
    @ObservationIgnored var pendingRoom: String?
    var selected: String? {
        didSet {
            if oldValue != selected {
                watching?.cancel()
                watching = nil
                jump += 1
                find = nil
                change = nil
                generation = UUID()
                active = nil
                posts = []
                roomError = false
                loading = false
                historyEnd = false
            }
        }
    }
    @ObservationIgnored var lastReceipt = [String: String]()
    var find: RoomFind?
    var posts = [Post]() { didSet { find?.revision += 1 } }
    var replies = [String: Quote]()
    var files = [String: URL]()
    var uploads = [String: Task<Void, Never>]()
    var drafts = [String: String]()
    var preview = false
    var busy = true
    var notice: String?
    var connection = "Connecting"
    var historyEnd = false
    var loading = false
    var roomError = false
    @ObservationIgnored private var watching: Task<Void, Never>?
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
        let visible = space?.members
        return rooms.filter { (visible?.contains($0.id) ?? true) && (!pinnedOnly || pinned.contains($0.id)) &&
            (filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter)) }
    }

    private let vault = Vault()
    private let root = URL.applicationSupportDirectory.appending(path: "Lattice")
    @ObservationIgnored private var syncing: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored var history = [String: [Post]]()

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
        pictures = Pictures(client)
        Task {
            let url = await client.avatarURL()
            if account === client { profile = url }
        }
        connection = "Connecting"
        syncingFailed = false
        syncing?.cancel()
        syncing = Task {
            do {
                let service = try await client.sync()
                guard !Task.isCancelled else { await service.stop(); return }
                var entries = [Channel]()
                directory = service
                let alerts = Task { await LocalAlerts.shared.listen(service, device: client.credentials.device) }
                defer { alerts.cancel() }
                for await update in service.updates {
                    guard !Task.isCancelled else { break }
                    switch update {
                    case .status(let status): connection = status
                    case .spaces(let edits):
                        spaces.apply(edits)
                        if space == nil { spaceID = nil }
                        ensureSelection()
                    case .list(let edits):
                        entries.apply(edits)
                        invitations = entries.filter(\.invited)
                        rooms = entries.filter { !$0.invited && !$0.isSpace }
                        pinned = Set(rooms.lazy.filter(\.favourite).map(\.id))
                        ensureSelection()
                        if let pendingRoom, rooms.contains(where: { $0.id == pendingRoom }) {
                            openWhenJoined(pendingRoom)
                        }
                        LocalAlerts.shared.route()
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
                LocalAlerts.shared.clear()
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
        verification = Verification()
        pictures = Pictures()
        profile = nil
        directory = nil
        active = nil
        preview = false
        spaces = []
        spaceID = nil
        rooms = []
        invitations = []
        pendingRoom = nil
        hub = nil
        posts = []
        selected = nil
        history = [:]
        lastReceipt = [:]
        uploads.values.forEach { $0.cancel() }
        files = [:]
        uploads = [:]
        drafts = [:]
        replies = [:]
        pinned = []
        filter = ""
        pinnedOnly = false
    }

    func ensureSelection() {
        let visible = space?.members
        if let room = current, visible?.contains(room.id) ?? true { return }
        if let room = rooms.first(where: { visible?.contains($0.id) ?? true }) { select(room.id) }
        else { selected = nil }
    }

    func chooseSpace(_ id: String?) {
        spaceID = id
        pinnedOnly = false
        filter = ""
        ensureSelection()
    }

    func select(_ id: String) {
        if space?.members.contains(id) == false { spaceID = nil }
        if pinnedOnly && !pinned.contains(id) { pinnedOnly = false }
        selected = id
        notice = nil
        if preview { posts = history[id] ?? [] }
        else if watching == nil { openSelectedRoom() }
    }

    func openSelectedRoom() {
        guard let id = selected, let account, let directory else { return }
        watching?.cancel()
        watching = Task { [weak self] in
            guard !Task.isCancelled else { return }
            await self?.watch(id, account: account, directory: directory)
        }
    }

    private func watch(_ id: String, account: Account, directory: DirectorySync) async {
        guard id == selected, self.account === account else { return }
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
                var rows = slots.compactMap { $0 }
                if rows.contains(where: { $0.quote?.sender == "" }) {
                    var originals = [String: Quote]()
                    for row in rows {
                        if let ref = row.reference { originals[ref.eventID] = ref }
                    }
                    for i in rows.indices {
                        if let q = rows[i].quote, q.sender.isEmpty, let ref = originals[q.eventID] {
                            rows[i].quote = ref
                        }
                    }
                }
                posts = rows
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
        guard selected == id, uploads[id] == nil else { return }
        if let file = files[id] {
            sendFile(file, room: id)
            return
        }
        guard let text = drafts[id],
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              preview || active != nil else { return }
        let quote = replies.removeValue(forKey: id)
        drafts[id] = nil
        jump += 1
        if preview {
            var post = Post(UUID().uuidString, user, "Robin", text, Date(), eventID: UUID().uuidString, quote: quote)
            post.editable = true
            post.avatar = user
            posts.append(post)
            history[id] = posts
        } else if let active, let account {
            Task {
                do { try await active.send(text, replyingTo: quote?.eventID) }
                catch {
                    guard account === self.account else { return }
                    notice = "Couldn’t queue the message. Your draft was restored."
                    if replies[id] == nil { replies[id] = quote }
                    drafts[id] = text + (drafts[id].map { "\n" + $0 } ?? "")
                }
            }
        }
    }

    func demo() {
        busy = false
        preview = true
        profile = user
        notice = nil
        connection = "Local preview"
        rooms = Sample.rooms
        var invite = Channel("brunch", "Weekend brunch")
        invite.invited = true
        invite.inviter = "@mira:studio.local"
        invitations = [invite]
        for i in rooms.indices {
            switch rooms[i].id {
            case "announcements": rooms[i].unread = 4
            case "development": rooms[i].unread = 12; rooms[i].mentions = 2
            case "music": rooms[i].unread = 3
            default: break
            }
        }
        spaces = [
            Community("studio", "Studio", ["general", "announcements", "design", "development", "feedback", "photography", "lab"]),
            Community("lab", "Lab", ["development", "feedback"]),
            Community("music", "Listening Club", ["music", "weekend"]),
            Community("photo", "Photo Walks", ["photography", "weekend"])
        ]
        spaceID = "studio"
        pinned = ["general", "design"]
        for room in rooms { history[room.id] = Sample.messages(room) }
        select("general")
    }
}
