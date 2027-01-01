import AppKit
import LatticeKit

/// Exercise the table's append and confirmation paths with a local echo.
func checkGroupedMessages(_ chat: Chat, table: NSTableView, snapshot: (String) -> Void) async {
    guard chat.preview, let first = chat.posts.last, first.sender == chat.user else { exit(145) }
    let original = chat.posts
    defer { chat.posts = original }
    let row = original.count + 1
    let text = "I'll bring the biscuits."
    let pending = Post("local", first.sender, first.name, text, first.date + 10, status: "Sending…")
    let sent = Post("remote", first.sender, first.name, text, first.date + 11, eventID: "remote")
    let driver = MessageList.Driver()
    driver.posts = [first, pending, sent, Post("later", first.sender, first.name, "Later", sent.date + 120),
                    Post("other", "Mira", "Mira", "Hi", sent.date + 121)]
    guard !driver.grouped(0), driver.grouped(1), driver.grouped(2), !driver.grouped(3), !driver.grouped(4)
    else { print("FAIL consecutive sends, time gap or sender change"); exit(145) }

    func compactCell() async -> MessageCell {
        try? await Task.sleep(for: .milliseconds(200))
        table.layoutSubtreeIfNeeded()
        guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? MessageCell,
              cell.avatar.isHidden, cell.author.isHidden, cell.post == chat.posts.last
        else { print("FAIL repeated sender header"); exit(145) }
        return cell
    }

    chat.posts.append(pending)
    let sending = await compactCell()
    let height = table.rect(ofRow: row).height
    let y = sending.body.convert(NSPoint.zero, to: nil).y
    guard !sending.time.isHidden, sending.time.stringValue == pending.status else { exit(145) }
    snapshot("sending")
    chat.posts[row - 1] = sent
    let confirmed = await compactCell()
    guard confirmed.time.isHidden, table.rect(ofRow: row).height == height,
          confirmed.body.convert(NSPoint.zero, to: nil).y == y
    else { print("FAIL confirmation moved the message"); exit(145) }
    snapshot("sent")
    chat.posts[row - 1].edited = true
    chat.posts[row - 1].readers = first.readers
    chat.posts[row - 2].readers = []
    let edited = await compactCell()
    guard edited.time.stringValue == "Edited", let receipts = edited.receipts,
          edited.replyButton.frame.maxX < receipts.frame.minX, table.rect(ofRow: row).height == height
    else { print("FAIL compact edit or receipt"); exit(145) }
    chat.posts[row - 1].quote = first.reference
    let reply = await compactCell()
    guard !reply.excerpt.isHidden, reply.excerpt.frame.maxY <= reply.body.frame.minY else { exit(145) }
    snapshot("reply")
    print("PASS grouped messages stay compact through sending, confirmation, edits, receipts and quotes")
}

/// Runs in the disposable preview after paging #general.
func checkTimeline(_ chat: Chat, table: NSTableView) async {
    guard chat.preview, chat.selected == "general", let driver = table.delegate as? MessageList.Driver else { exit(81) }
    func firstVisible() -> (id: String, offset: CGFloat)? {
        let row = table.rows(in: table.visibleRect).location
        guard row > 0, row <= chat.posts.count else { return nil }
        return (chat.posts[row - 1].id, table.visibleRect.minY - table.rect(ofRow: row).minY)
    }
    let anchor = firstVisible()
    chat.select("music")
    try? await Task.sleep(for: .milliseconds(200))
    chat.select("general")
    try? await Task.sleep(for: .milliseconds(300))
    // Measure where the same row appears in the viewport, independent of offscreen row estimates.
    guard let anchor, let restored = firstVisible(), anchor.id == restored.id, abs(anchor.offset - restored.offset) <= 1 else {
        print("FAIL room scroll position", anchor?.offset as Any, firstVisible()?.offset as Any)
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
