import SwiftUI
import LatticeKit

@Observable final class Chat {
    var account: Account?
    var verification = Verification()
    let voice = VoiceSession()
    var pictures = Pictures()
    var change: MessageChange?
    var profile: String?
    var displayName: String?
    var directory: DirectorySync?
    var active: Conversation? {
        didSet { if active == nil { members.typing(false) } }
    }
    var members = RoomMembers()
    var sidebarSession = UUID()
    var folders = SidebarFolders() {
        didSet {
            guard let account, folders != oldValue else { return }
            do { try folders.save(to: account.sidebarFile) }
            catch { notice = "Couldn't save sidebar folders." }
        }
    }
    var mutes = NotificationMutes()
    var readTasks = [SidebarTarget: Task<Void, Never>]()
    var graph = SpaceGraph([]) { didSet { mutes.graph = graph } }
    var spaces = [Community]() { didSet { graph = SpaceGraph(spaces) } }
    private(set) var scope: RoomScope = .home
    var spaceID: String? {
        if case .space(let id) = scope { return id }
        return nil
    }
    var space: Community? { spaceID.flatMap { graph.space($0) } }
    var rooms = [Channel]()
    var invitations = [Channel]()
    var hub: RoomTask?
    @ObservationIgnored var pendingRoom: String?
    private(set) var threadRoot: String?
    private(set) var tabIDs = [String]()
    var roomTabs: [Channel] {
        let open = Set(tabIDs)
        var byID = [String: Channel]()
        for room in rooms where open.contains(room.id) {
            byID[room.id] = room
            if byID.count == open.count { break }
        }
        return tabIDs.compactMap { byID[$0] }
    }
    private(set) var selected: String? {
        didSet {
            if oldValue != selected {
                members.stop()
                members = RoomMembers(account: account, room: selected, preview: preview)
                resetTimeline()
            }
        }
    }
    @ObservationIgnored var lastReceipt = [String: String]()
    var find: RoomFind?
    var posts = [Post]() { didSet { find?.revision += 1 } }
    var replies = [String: Quote]() { didSet { trackDrafts(oldValue, replies) } }
    var files = [String: URL]()
    let clipboard = ClipboardFiles()
    var viewedImage: ViewedImage?
    var uploads = [String: Task<Void, Never>]()
    var drafts = [String: String]() { didSet { trackDrafts(oldValue, drafts) } }
    @ObservationIgnored var draftStorage = DraftStorage()
    @ObservationIgnored var pendingSendActions = Set<String>()
    var preview = false
    var busy = true
    var notice: String?
    var connection = "Connecting"
    var historyEnd = false
    var loading = false
    var roomError = false
    @ObservationIgnored private var watching: Task<Void, Never>?
    var filter = ""
    var pinned = Set<String>()
    var jump = 0
    var switchingRooms = false
    var showingMembers = false
    var recoveryOpen = false
    var hasSavedSession = false
    @ObservationIgnored let connectivity = Connectivity()
    var current: Channel? { rooms.first { $0.id == selected } }
    var user: String { account?.credentials.user ?? "@robin:studio.local" }
    var joined: Bool { preview || account != nil }
    func includes(_ room: Channel, in target: RoomScope? = nil) -> Bool {
        switch target ?? scope {
        case .home: true
        case .favourites: pinned.contains(room.id)
        case .people: room.isDirect
        case .outside: !room.isDirect && !graph.hasParent(room.id)
        case .space(let id): graph.space(id)?.members.contains(room.id) == true
        }
    }

    var filtered: [Channel] {
        rooms.filter { includes($0) && (filter.isEmpty || $0.title.localizedCaseInsensitiveContains(filter)) }
    }

    private let vault: Vault
    private let root: URL

    init(vault: Vault = Vault(), root: URL = URL.applicationSupportDirectory.appending(path: "Lattice")) {
        self.vault = vault
        self.root = root
    }
    @ObservationIgnored private var syncing: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored var history = [String: [Post]]()

    func restore() async {
        guard !joined else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do {
            guard let saved = try await vault.load() else {
                hasSavedSession = false
                return
            }
            hasSavedSession = true
            begin(try await Account.restore(saved, root: root))
        } catch let error as SessionStorageError {
            hasSavedSession = true
            storageNotice(error)
        } catch {
            hasSavedSession = true
            notice = "Couldn’t open the saved Matrix session. Your Keychain entry is unchanged."
        }
    }

    private func storageNotice(_ error: SessionStorageError) {
        switch error {
        case .alreadySaved:
            hasSavedSession = true
            notice = "A Matrix session is already saved on this Mac. Resume it before switching accounts."
        case .denied:
            notice = "Keychain access was denied. Try again and allow Lattice to access your session."
        case .locked:
            notice = "Keychain is unavailable. Unlock your login keychain and try again."
        case .other(let status):
            notice = "Couldn’t access your Matrix session in Keychain (error \(status))."
        }
    }

    func exitPreview() async {
        guard preview, !busy else { return }
        await end()
        // A preview launch skips restoration. Check for an existing device before offering login.
        await restore()
    }

    func login(_ server: String, _ username: String, _ password: String) async {
        guard !busy, !joined else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do {
            let client = try await Account.login(server, username: username, password: password, root: root)
            do { try await vault.save(client.credentials) }
            catch {
                try? await client.logout()
                try? await client.eraseLocalData()
                throw error
            }
            hasSavedSession = true
            begin(client)
        } catch Problem.invalidServer {
            notice = "Enter an HTTPS homeserver URL."
        } catch let error as SessionStorageError {
            storageNotice(error)
        } catch {
            notice = "Sign-in failed. Check the server URL and password. This build requires password login and Sliding Sync."
        }
    }

    func begin(_ client: Account) {
        do { folders = try SidebarFolders.load(from: client.sidebarFile) }
        catch { notice = "Couldn’t load sidebar folders." }
        do { try mutes.load(from: client.mutesFile) }
        catch { notice = "Couldn’t load muted notifications on this Mac." }
        account = client
        pictures = Pictures(client)
        Task {
            if let value = try? await client.ownProfile(), account === client {
                profile = value.avatar
                displayName = value.name
            }
        }
        connectivity.observe(self)
        startSync(client)
    }

    func startSync(_ client: Account) {
        connection = "Connecting"
        syncing?.cancel()
        syncing = Task {
            do {
                let service = try await client.sync(includePreviews: Preferences.notificationPreviewsEnabled)
                guard !Task.isCancelled else { await service.stop(); return }
                var entries = [Channel]()
                directory = service
                var alerts: Task<Void, Never>?
                defer { alerts?.cancel() }
                for await update in service.updates {
                    guard !Task.isCancelled else { break }
                    switch update {
                    case .status(let status):
                        connection = status
                        connectivity.update(status)
                    case .spaces(let edits):
                        spaces.apply(edits)
                        // Buffer incoming alerts until the first Space membership snapshot
                        // has applied any saved mutes to their rooms.
                        if alerts == nil {
                            alerts = Task { await LocalAlerts.shared.listen(service, device: client.credentials.device) }
                        }
                        if spaceID != nil, space == nil { scope = .home }
                        ensureSelection()
                        if let pendingRoom { openWhenJoined(pendingRoom) }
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
                connection = "Sync stopped"
                connectivity.update(connection)
            }
        }
    }

    func end() async {
        busy = true
        defer { busy = false }
        readTasks.values.forEach { $0.cancel() }
        readTasks = [:]
        await voice.leave()
        if let account {
            await connectivity.cancel()
            await flushDrafts()
            await directory?.stop()
            do {
                try await account.logout()
                LocalAlerts.shared.clear()
            } catch {
                notice = "Couldn’t sign out on the server. Reconnect and try again."
                connectivity.observe(self)
                if let directory { await directory.start() }
                else { startSync(account) }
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
        sidebarSession = UUID()
        folders = SidebarFolders()
        mutes = NotificationMutes()
        draftStorage = DraftStorage()
        pendingSendActions.removeAll()
        verification = Verification()
        pictures = Pictures()
        profile = nil
        displayName = nil
        directory = nil
        active = nil
        switchingRooms = false
        showingMembers = false
        preview = false
        spaces = []
        scope = .home
        rooms = []
        invitations = []
        pendingRoom = nil
        hub = nil
        posts = []
        selected = nil
        tabIDs = []
        history = [:]
        lastReceipt = [:]
        uploads.values.forEach { $0.cancel() }
        viewedImage = nil
        clipboard.clear()
        files = [:]
        uploads = [:]
        drafts = [:]
        replies = [:]
        pinned = []
        filter = ""
    }

    func ensureSelection() {
        if let room = current, includes(room) { return }
        if let room = rooms.first(where: { includes($0) }) { select(room.id) }
        else { selected = nil }
    }

    func chooseSpace(_ id: String?) {
        chooseScope(id.map(RoomScope.space) ?? .home)
    }

    func chooseScope(_ next: RoomScope) {
        scope = next
        filter = ""
        ensureSelection()
    }

    func moveTab(_ id: String, to target: String) {
        guard id != target, let from = tabIDs.firstIndex(of: id),
              let to = tabIDs.firstIndex(of: target) else { return }
        tabIDs.move(fromOffsets: IndexSet(integer: from), toOffset: from < to ? to + 1 : to)
    }

    @discardableResult
    func closeTab(_ id: String) -> Bool {
        var ids = roomTabs.map(\.id)
        guard ids.count > 1, let index = ids.firstIndex(of: id) else { return false }
        ids.remove(at: index)
        tabIDs = ids
        if selected == id { select(ids[min(index, ids.count - 1)]) }
        return true
    }

    func select(_ id: String, inNewTab: Bool = false) {
        if !tabIDs.contains(id) {
            if inNewTab || tabIDs.isEmpty {
                tabIDs.append(id)
            } else {
                // An empty Space can leave the workspace without a selected room.
                let index = selected.flatMap { tabIDs.firstIndex(of: $0) } ?? tabIDs.count - 1
                tabIDs[index] = id
            }
        }

        if scope != .home, let room = rooms.first(where: { $0.id == id }), !includes(room) {
            scope = .home
            filter = ""
        }
        if scope.usesFolders && filter.isEmpty && !folders.folders.isEmpty,
           let room = rooms.first(where: { $0.id == id }) {
            let section = room.isVoice ? "voice" : room.isDirect ? "direct" : "channels"
            let scope = section + "/" + (spaceID ?? "")
            if let folder = folders.folders.first(where: { !$0.expanded && $0.scope == scope && $0.items.contains(id) }) {
                folders.toggle(folder.id)
            }
        }
        if selected == id, threadRoot != nil { resetTimeline() }
        selected = id
        notice = nil
        if preview { posts = history[id] ?? [] }
        else if watching == nil { openSelectedRoom() }
    }

    // Drop the previous timeline synchronously, including on a same-room thread change.
    // This closes the send window before the new async subscription starts.
    private func resetTimeline(thread: String? = nil) {
        watching?.cancel()
        watching = nil
        generation = UUID()
        jump += 1
        find = nil
        change = nil
        active = nil
        posts = []
        roomError = false
        loading = false
        historyEnd = false
        threadRoot = thread
    }

    func openThread(_ post: Post) {
        guard let event = post.eventID,
              posts.contains(where: { $0.eventID == event }), threadRoot == nil else { return }
        openThread(root: post.threadRoot ?? event)
    }

    func openThread(root: String) {
        guard let id = selected, threadRoot != root else { return }
        let sample = preview ? history[id]?.first(where: { $0.eventID == root }) : nil
        if preview && sample == nil { return }
        resetTimeline(thread: root)
        if let sample {
            posts = [sample] + (history[draftKey(id)] ?? [])
            historyEnd = true
        } else {
            openSelectedRoom()
        }
    }

    func openSelectedRoom() {
        guard let id = selected, let account, let directory else { return }
        restoreDraft(for: id)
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
            guard !Task.isCancelled, generation == ticket else { return }
            let timeline = try await account.open(id, threadRoot: threadRoot)
            guard !Task.isCancelled, generation == ticket else { return }
            active = timeline
            historyEnd = timeline.initiallyAtStart
            var slots = [TimelineSlot]()
            var initial = true
            for await batch in timeline.updates {
                guard !Task.isCancelled, generation == ticket else { return }
                slots.apply(batch)
                var rows = slots.visiblePosts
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
                refreshDraftReply(for: id)
                if initial {
                    initial = false
                    if threadRoot == nil && posts.count < 20 {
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

    @discardableResult
    func older() async -> Bool {
        guard !loading, !historyEnd, let id = selected, !Task.isCancelled else { return false }
        if preview {
            let anchor = posts.first?.date ?? Date()
            posts.insert(contentsOf: Sample.earlier(anchor), at: 0)
            history[id] = posts
            return true
        }
        guard let active else { return false }
        loading = true
        defer { if active === self.active { loading = false } }
        do {
            let end = try await active.older()
            guard active === self.active else { return false }
            historyEnd = end
            return true
        } catch {
            if active === self.active && !Task.isCancelled { notice = "Couldn’t load older messages. Try again." }
            return false
        }
    }

    func send(_ id: String) {
        guard let selected, draftKey(selected) == id, uploads[id] == nil else { return }
        members.typing(false)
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
            post.mentions = Mention.ids(in: text)
            appendPreview(post, key: id)
        } else if let active, let account {
            Task {
                do { try await active.send(text, replyingTo: quote?.eventID, mentioning: Mention.ids(in: text)) }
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
            case "mira-direct": rooms[i].unread = 1; rooms[i].unreadNotifications = 1
            default: break
            }
        }
        spaces = [
            Community("studio", "Studio", ["general", "announcements", "design", "development", "feedback", "photography", "lab", "studio-lounge"]),
            Community("lab", "Lab", ["development", "feedback"]),
            Community("listening", "Listening Club", ["music", "weekend"]),
            Community("photo", "Photo Walks", ["photography", "weekend"])
        ]
        scope = .space("studio")
        pinned = ["general", "design"]
        for room in rooms { history[room.id] = Sample.messages(room) }
        seedPreviewThread()
        select("general")
    }
}
