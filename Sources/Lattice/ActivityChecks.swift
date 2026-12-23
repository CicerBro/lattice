import AppKit

func checkActivity(_ chat: Chat, table: NSTableView) async {
    var filter = AlertFilter()
    guard !filter.accepts("off", mention: true, mode: .off, visible: false),
          !filter.accepts("quiet", mention: false, mode: .mentions, visible: false),
          !filter.accepts("focused", mention: true, mode: .all, visible: true),
          filter.accepts("mention", mention: true, mode: .mentions, visible: false),
          !filter.accepts("mention", mention: true, mode: .all, visible: false),
          filter.accepts("message", mention: false, mode: .all, visible: false)
    else { print("FAIL alert policy"); exit(38) }
    chat.pinnedOnly = true
    chat.filter = "other room"
    guard !chat.openAlert("missing"), chat.selected == "music",
          chat.openAlert("development"), chat.selected == "development",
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
    await service.stop()
    for _ in 0..<100 where chat.connection == "Connected" {
        try? await Task.sleep(for: .milliseconds(20))
    }
    guard chat.connection != "Connected" else { print("FAIL sync did not stop"); exit(88) }
    chat.connectivity.resume()
    chat.connectivity.resume()
    for _ in 0..<200 where chat.connection != "Connected" {
        try? await Task.sleep(for: .milliseconds(25))
    }
    guard chat.connection == "Connected", chat.active === conversation, chat.directory === service else {
        print("FAIL resume existing sync"); exit(89)
    }
    print("PASS sync resumed after a wake without replacing the open conversation")
}
