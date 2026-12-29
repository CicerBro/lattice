import AppKit
import LatticeKit

private func checkDockBadge() throws {
    let chat = Chat()
    chat.preview = true
    var room = Channel("room", "Room")
    room.unread = 12
    room.unreadNotifications = 5
    room.mentions = 2
    var dm = Channel("dm", "DM")
    dm.isDirect = true
    dm.unread = 4
    dm.unreadNotifications = 3
    dm.mentions = 1
    var quiet = Channel("quiet", "Quiet")
    quiet.unread = 8
    quiet.markedUnread = true
    chat.rooms = [room, dm, quiet]
    chat.filter = "quiet"
    guard chat.badgeCount(for: .off) == 0, chat.badgeCount(for: .mentions) == 3,
          chat.badgeCount(for: .directAndMentions) == 5, chat.badgeCount(for: .all) == 5
    else { print("FAIL Dock notification modes"); exit(1) }
    let dot = UnreadActivity(hasUnread: true)
    guard chat.activity(for: quiet, mode: .all) == dot,
          chat.activity(for: dm, mode: .off) == dot,
          chat.activity(for: dm, mode: .mentions).count == 1,
          chat.activity(for: dm, mode: .directAndMentions).count == 3,
          chat.activity(for: room, mode: .all).count == 2
    else { print("FAIL unread dots and priority counts"); exit(1) }
    var silentDM = dm
    silentDM.mentions = 0
    silentDM.unreadNotifications = 0
    guard chat.activity(for: silentDM, mode: .all) == dot else { print("FAIL silent DM"); exit(1) }
    chat.rooms[1].alerts = .mentions
    guard chat.badgeCount(for: .all) == 3 else { print("FAIL Matrix mentions only"); exit(1) }
    chat.rooms[1].alerts = .muted
    guard chat.badgeCount(for: .all) == 2, chat.activity(for: chat.rooms[1], mode: .all) == UnreadActivity()
    else { print("FAIL Matrix mute"); exit(1) }
    chat.rooms[1].alerts = .inherit
    let people = chat.activity(for: .all) { chat.includes($0, in: .people) }
    guard people.count == 3 else { print("FAIL People includes DMs regardless of search"); exit(1) }
    guard chat.activity(for: .all, in: [quiet, room]).count == 2,
          chat.activity(for: .all, in: [quiet]) == dot
    else { print("FAIL collapsed folder includes only its current rooms"); exit(1) }
    chat.spaces = [Community("top", "Top", ["sub"]), Community("sub", "Sub", ["room"])]
    try chat.mutes.set(.space("top"), until: .distantFuture)
    guard chat.badgeCount(for: .all) == 3, chat.activity(for: room, mode: .all) == UnreadActivity()
    else { print("FAIL sidebar and Dock Space mute"); exit(1) }
    try chat.mutes.set(.room("dm"), until: .distantFuture)
    guard chat.badgeCount(for: .directAndMentions) == 0 else { print("FAIL Dock DM mute"); exit(1) }
    try chat.mutes.set(.room("dm"), until: nil)
    chat.markAsRead(.room("dm"), share: false)
    guard chat.badgeCount(for: .all) == 0, chat.activity(for: chat.rooms[1], mode: .all) == UnreadActivity()
    else { print("FAIL sidebar and Dock mark as read"); exit(1) }
    print("PASS unread dots, silent DMs, mentions, Matrix mutes and People totals")
    print("PASS Dock counts follow notification modes, room and Space mutes, and read state")
}

private func checkSidebarActions() async throws {
    let chat = Chat()
    chat.preview = true
    chat.rooms = ["one", "two", "other"].map { id in
        var channel = Channel(id, id)
        channel.unread = 4
        channel.mentions = 1
        channel.markedUnread = true
        return channel
    }
    chat.spaces = [Community("top", "Top", ["one", "sub"]), Community("sub", "Sub", ["two"])]
    chat.select("other")
    chat.filter = "other"
    chat.markAsRead(.room("one"), share: false)
    guard chat.rooms.filter(\.hasUnread).map(\.id) == ["two", "other"] else { exit(112) }
    chat.markAsRead(.space("top"), share: false)
    guard chat.rooms.filter(\.hasUnread).map(\.id) == ["other"], chat.selected == "other",
          chat.filter == "other" else { exit(113) }
    print("PASS room and nested Space mark as read preserve selection and filters")

    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try chat.mutes.load(from: file)
    try chat.mutes.set(.room("one"), until: .distantFuture)
    try chat.mutes.set(.space("top"), until: .now.addingTimeInterval(900))
    let restored = NotificationMutes()
    try restored.load(from: file)
    restored.graph = chat.graph
    guard restored.contains("one"), restored.contains("two"), !restored.contains("other"),
          restored.deadline(.room("one")) == .distantFuture else { exit(114) }
    try restored.set(.space("sub"), until: .distantFuture)
    try restored.set(.space("top"), until: nil)
    guard restored.contains("one"), restored.mutingSpace(for: "two") == "sub" else { exit(115) }
    restored.graph = SpaceGraph([Community("sub", "Sub", ["new"])])
    guard !restored.contains("two"), restored.contains("new") else { exit(116) }
    try restored.set(.room("one"), until: .now.addingTimeInterval(0.05))
    try await Task.sleep(for: .milliseconds(100))
    let relaunched = NotificationMutes()
    try relaunched.load(from: file)
    guard !restored.contains("one"), !relaunched.contains("one") else { exit(117) }
    print("PASS persistent, overlapping and expired mutes follow Space membership")
}

private func checkGroupPreferences() {
    let suite = "Lattice.sidebar-tests." + UUID().uuidString
    guard let store = UserDefaults(suiteName: suite) else { exit(144) }
    defer { store.removePersistentDomain(forName: suite) }
    let preferences = Preferences(store: store)
    let groups = SidebarGroup.allCases
    guard preferences.visibleGroups == groups else { exit(145) }
    for group in groups {
        preferences[shows: group] = false
        let restored = Preferences(store: store)
        guard restored.visibleGroups == groups.filter({ $0 != group }) else { exit(146) }
        preferences[shows: group] = true
    }
    guard Preferences(store: store).visibleGroups == groups else { exit(147) }
    print("PASS sidebar group preferences default to visible and persist independently")
}

private func checkBuiltInGroups() {
    checkGroupPreferences()
    let chat = Chat()
    chat.preview = true
    var dm = Channel("dm", "Mira")
    dm.isDirect = true
    chat.rooms = [dm, Channel("one", "Book club"), Channel("two", "Design"), Channel("three", "Studio")]
    chat.spaces = [Community("top", "Top", ["two", "sub"]), Community("sub", "Nested", ["three"])]
    chat.pinned = ["dm", "two"]
    chat.chooseScope(.people)
    guard chat.filtered.map(\.id) == ["dm"], chat.selected == "dm" else { exit(132) }
    chat.chooseScope(.favourites)
    guard chat.filtered.map(\.id) == ["dm", "two"], chat.selected == "dm" else { exit(133) }
    chat.toggleFavourite("dm")
    guard chat.selected == "two" else { exit(134) }
    chat.toggleFavourite("two")
    guard chat.filtered.isEmpty, chat.selected == nil, chat.scope == .favourites else { exit(135) }
    chat.chooseScope(.outside)
    guard chat.filtered.map(\.id) == ["one"], chat.selected == "one" else { exit(136) }
    chat.filter = "Design"
    guard chat.filtered.isEmpty else { exit(137) }
    chat.chooseSpace("sub")
    guard chat.filtered.map(\.id) == ["three"], chat.selected == "three", chat.filter.isEmpty else { exit(138) }
    chat.chooseScope(.people)
    chat.select("one")
    guard chat.scope == .home, chat.filtered == chat.rooms else { exit(139) }
    chat.spaces = []
    chat.chooseScope(.outside)
    guard chat.filtered.map(\.id) == ["one", "two", "three"] else { exit(140) }
    print("PASS Home, Favourites, People and rooms outside nested Spaces")
}

func checkActivity(_ chat: Chat, table: NSTableView) async {
    checkBuiltInGroups()
    do {
        try checkDockBadge()
        try await checkSidebarActions()
    }
    catch { print("FAIL sidebar actions", error); exit(118) }
    var filter = AlertFilter()
    guard !filter.accepts("off", mention: true, mode: .off, visible: false),
          !filter.accepts("muted", mention: true, mode: .all, visible: false, muted: true),
          !filter.accepts("muted", mention: true, mode: .all, visible: false),
          !filter.accepts("quiet", mention: false, isDirect: true, mode: .mentions, visible: false),
          filter.accepts("dm", mention: false, isDirect: true, mode: .directAndMentions, visible: false),
          filter.accepts("tag", mention: true, mode: .directAndMentions, visible: false),
          !filter.accepts("room", mention: false, mode: .directAndMentions, visible: false),
          !filter.accepts("openDM", mention: false, isDirect: true, mode: .directAndMentions, visible: true),
          !filter.accepts("mutedDM", mention: false, isDirect: true, mode: .directAndMentions, visible: false, muted: true),
          !filter.accepts("focused", mention: true, mode: .all, visible: true),
          filter.accepts("mention", mention: true, mode: .mentions, visible: false),
          !filter.accepts("mention", mention: true, mode: .all, visible: false),
          filter.accepts("message", mention: false, mode: .all, visible: false)
    else { print("FAIL alert policy"); exit(38) }
    chat.chooseScope(.favourites)
    chat.filter = "other room"
    guard !chat.openAlert("missing"), chat.scope == .favourites,
          chat.openAlert("development"), chat.selected == "development", chat.scope == .home,
          chat.filtered.contains(where: { $0.id == "development" }),
          chat.current?.hasUnread == true else { print("FAIL notification route"); exit(39) }
    guard chat.openAlert("general", thread: "general8"), chat.threadRoot == "general8",
          chat.openAlert("general"), chat.threadRoot == nil, chat.openAlert("development") else {
        print("FAIL thread alert route"); exit(90)
    }
    print("PASS alert filters, deduplication and navigation across Spaces and threads")
    // A shell-launched snapshot may never become the key window.
    guard let clip = table.enclosingScrollView?.contentView else { exit(40) }
    final class Focus { var active = false }
    let focus = Focus()
    let position = ReadingPosition(isForeground: { _ in focus.active })
    position.observe(table, clip: clip)
    defer { position.update(nil) { _ in } }
    var reports = [String]()
    position.update("first") { reports.append($0) }
    try? await Task.sleep(for: .milliseconds(800))
    guard reports.isEmpty else { print("FAIL background receipt"); exit(41) }
    focus.active = true
    position.recheck()
    try? await Task.sleep(for: .milliseconds(100))
    position.update("latest") { reports.append($0) }
    for _ in 0..<30 where reports.isEmpty {
        try? await Task.sleep(for: .milliseconds(100))
    }
    guard reports == ["latest"] else { print("FAIL read dwell", reports); exit(42) }
    print("PASS background suppression and foreground dwell on the latest event")
}

func checkReconnect(_ chat: Chat) async {
    guard let service = chat.directory, let conversation = chat.active else { exit(87) }
    guard chat.memberPresence(for: chat.user, reported: .offline) == .online,
          chat.memberPresence(for: "@other:localhost", reported: nil) == nil,
          chat.memberPresence(for: "@other:localhost", reported: .away) == .away
    else { print("FAIL connected member presence"); exit(87) }
    await service.stop()
    for _ in 0..<100 where chat.connection == "Connected" {
        try? await Task.sleep(for: .milliseconds(20))
    }
    guard chat.connection != "Connected", chat.memberPresence(for: chat.user, reported: .online) != .online,
          chat.memberPresence(for: "@other:localhost", reported: .online) == nil
    else { print("FAIL sync did not stop or stale member presence"); exit(88) }
    chat.connectivity.resume()
    chat.connectivity.resume()
    for _ in 0..<200 where chat.connection != "Connected" {
        try? await Task.sleep(for: .milliseconds(25))
    }
    guard chat.memberPresence(for: chat.user, reported: nil) == .online,
          chat.active === conversation, chat.directory === service else {
        print("FAIL resume existing sync"); exit(89)
    }
    print("PASS sync resumed after a wake without replacing the open conversation")
    print("PASS own presence follows sync across disconnect and reconnect")
}
