import AppKit
import LatticeKit

/// Runs in the disposable preview after paging #general.
func checkTimeline(_ chat: Chat, table: NSTableView) async {
    guard chat.preview, chat.selected == "general", let driver = table.delegate as? MessageList.Driver else { exit(81) }
    func firstVisible() -> String? {
        let row = table.rows(in: table.visibleRect).location
        return row > 0 && row <= chat.posts.count ? chat.posts[row - 1].id : nil
    }
    let anchor = firstVisible()
    let y = table.visibleRect.minY
    chat.select("music")
    try? await Task.sleep(for: .milliseconds(200))
    chat.select("general")
    try? await Task.sleep(for: .milliseconds(300))
    // AppKit can round each clip origin by a backing pixel during the two resizes.
    guard let anchor, anchor == firstVisible(), abs(table.visibleRect.minY - y) <= 1 else {
        print("FAIL room scroll position", y, table.visibleRect.minY)
        exit(82)
    }
    print("PASS room switch restores the visible event and offset")
    func visible(_ index: Int) -> Bool { table.visibleRect.intersects(table.rect(ofRow: index + 1)) }
    guard let marker = chat.posts.firstIndex(where: \.readMarker), !visible(marker) else { exit(83) }
    driver.navigation.jumpToUnread()
    guard visible(marker), let i = chat.posts.firstIndex(where: { $0.reactions.count > 0 }),
          let cell = table.view(atColumn: 0, row: i + 1, makeIfNecessary: true) as? MessageCell,
          let original = chat.posts.firstIndex(where: { $0.eventID == chat.posts[i].quote?.eventID }),
          let menu = cell.actionMenu(),
          menu.item(withTitle: "Jump to original") != nil, menu.item(withTitle: "Start thread") != nil,
          menu.item(withTitle: "Remove message…") == nil else { print("FAIL unread jump or context menu"); exit(84) }
    cell.excerpt.performClick(nil)
    guard visible(original) else { print("FAIL jump to original"); exit(85) }
    print("PASS jump to unread, contextual actions and quote navigation")
    guard let entry = table.view(atColumn: 0, row: i + 1, makeIfNecessary: true) as? MessageCell else { exit(86) }
    guard let heart = entry.reactions.subviews.first as? PointingButton else { exit(86) }
    let tip = entry.reactions.view(heart, stringForToolTip: 0, point: .zero, userData: nil)
    let time = (chat.posts[i].date + 42).formatted(date: .abbreviated, time: .standard)
    guard tip.hasPrefix("❤️  3\nRobin (\(chat.user)) · \(time)"),
          tip.contains("Jules"), tip.contains("Mira"), !tip.contains("Theo"),
          tip.hasSuffix("Remove your reaction") else { print("FAIL reaction details"); exit(86) }
    print("PASS reaction hover shows the emoji, senders and local time")
    entry.reactions.showMenu(entry)
    try? await Task.sleep(for: .milliseconds(300))
    guard let card = entry.reactions.popover, card.isShown else { print("FAIL emoji picker"); exit(87) }
    card.close()
    let custom = "🦦"
    entry.reactions.toggle?(custom)
    guard chat.posts[i].reactions.contains(where: { $0.key == custom && $0.mine }) else { exit(88) }
    entry.reactions.toggle?(custom)
    guard !chat.posts[i].reactions.contains(where: { $0.key == custom }) else { exit(89) }
    print("PASS open emoji picker and toggle custom reaction")

    var pending = Post("local", chat.user, "Robin", "Example", Date(), status: "Failed to send")
    pending.pendingTransactionID = "local"
    pending.failureIsRecoverable = true
    let sample = MessageCell()
    sample.configure(pending, false, chat.user, pictures: chat.pictures, insideThread: false)
    guard let actions = sample.actionMenu(), actions.item(withTitle: "Retry sending") != nil,
          actions.item(withTitle: "Discard message…") != nil, actions.item(withTitle: "Reply") == nil,
          MessageCell.hasFooter(pending, insideThread: true) else { print("FAIL failed message actions"); exit(90) }
    print("PASS failed sends expose retry and discard")
}
