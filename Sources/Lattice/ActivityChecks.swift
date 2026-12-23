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
    print("PASS alert filters, deduplication and navigation across Spaces")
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
