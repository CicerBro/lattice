import AppKit
import SwiftUI
import LatticeKit

extension NSView {
    func find<T: NSView>(_ type: T.Type) -> T? {
        if let match = self as? T { return match }
        for child in subviews {
            if let match = child.find(type) { return match }
        }
        return nil
    }
}

func footprint() -> Int {
    var usage = rusage_info_v2()
    let status = withUnsafeMutablePointer(to: &usage) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V2, $0)
        }
    }
    return status == 0 ? Int(usage.ri_phys_footprint / 1_048_576) : -1
}

// Never touch the user's account or Keychain in snapshot mode.
func verify(_ chat: Chat, _ preferences: Preferences) async {
    guard let dir = ProcessInfo.processInfo.environment["APP_SNAPSHOT"],
          dir.hasPrefix("/tmp/") || dir.hasPrefix("/private/tmp/") else { exit(2) }
    chat.busy = false
    try? await Task.sleep(for: .milliseconds(500))
    guard let window = NSApp.windows.first(where: { $0.canBecomeMain }),
          let content = window.contentView else { exit(3) }
    window.setContentSize(NSSize(width: 1466, height: 851)) // grid: ok measured Discord geometry
    window.center()
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    if CommandLine.arguments.contains("--image-check") {
        await checkImageQueue()
        await checkMediaInputs()
        await checkVoiceSession()
        exit(0)
    }
    if CommandLine.arguments.contains("--call-benchmark") {
        chat.demo()
        try? await Task.sleep(for: .seconds(5))
        await checkLiveKit()
        exit(0)
    }
    if CommandLine.arguments.contains("--sync-benchmark") {
        await syncedBenchmark(chat, content, preferences)
        exit(0)
    }
    if CommandLine.arguments.contains("--benchmark") {
        chat.demo()
        try? await Task.sleep(for: .seconds(5))
        if CommandLine.arguments.contains("--rooms-only") {
            for i in 0..<200 {
                chat.select(i.isMultiple(of: 2) ? "design" : "general")
                try? await Task.sleep(for: .milliseconds(25))
            }
            try? await Task.sleep(for: .seconds(4))
            print("After 200 switches and 4s rest MiB", footprint())
        } else {
            await benchmark(chat, content, window)
        }
        exit(0)
    }
    let suite = "local.Lattice.test." + UUID().uuidString
    guard let store = UserDefaults(suiteName: suite) else { exit(36) }
    let test = Preferences(store: store)
    guard test.theme == .dark, test.alerts == .off, !test.publicReceipts, !test.shareTyping,
          test.showRoomAvatars, test.showTopics, !test.showNotificationPreviews else { exit(21) }
    test.showNotificationPreviews = true
    test.alerts = .mentions
    test.publicReceipts = true
    test.shareTyping = true
    test.theme = .light
    test.showRoomAvatars = false
    test.showTopics = false
    let restored = Preferences(store: store)
    store.removePersistentDomain(forName: suite)
    guard restored.theme == .light, restored.alerts == .mentions, restored.publicReceipts, restored.shareTyping,
          !restored.showRoomAvatars, !restored.showTopics, restored.showNotificationPreviews else { exit(37) }
    print("PASS dark default and saved appearance preferences")
    await checkRoomSearch()
    await snapshotPages(chat, preferences, dir: dir, window: window, content: content)
    exit(0)
}

private func benchmark(_ chat: Chat, _ content: NSView, _ window: NSWindow) async {
    let start = footprint()
    for _ in 0..<30 {
        content.layoutSubtreeIfNeeded()
        if content.find(NSTableView.self)?.numberOfRows == chat.posts.count + 1 { break }
        try? await Task.sleep(for: .milliseconds(100))
    }
    guard let list = content.find(NSTableView.self),
          let index = chat.posts.firstIndex(where: { $0.reactions.count > 0 }),
          let message = list.view(atColumn: 0, row: index + 1, makeIfNecessary: true) as? MessageCell
    else { print("FAIL profile row"); exit(34) }
    for sender in [message.author, message.quotedAuthor] {
        sender.performClick(nil)
        try? await Task.sleep(for: .milliseconds(300))
        guard sender.popover?.isShown == true else { print("FAIL profile"); exit(35) }
        sender.popover?.close()
    }
    print("PASS open sender and quoted sender profiles")
    guard let editor = content.find(Composer.Input.self) else { exit(10) }
    await checkRoomTabs(chat, window: window, editor: editor)
    await checkRoomSwitcher(chat, window: window, editor: editor)
    window.makeFirstResponder(editor)
    await checkMentionCompletion(editor, chat: chat)
    editor.insertText("First line", replacementRange: NSRange(location: 0, length: 0))
    func pressReturn(_ flags: NSEvent.ModifierFlags) {
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36)!
        editor.keyDown(with: key)
    }
    pressReturn(.shift)
    guard chat.drafts["general"] == "First line\n" else { print("FAIL Shift-Return"); exit(11) }
    pressReturn([])
    guard chat.posts.last?.text == "First line\n" else { print("FAIL Return"); exit(12) }
    print("PASS Return sends and Shift-Return inserts a newline")
    chat.drafts["general"] = "Example"
    chat.select("music")
    try? await Task.sleep(for: .milliseconds(200))
    guard chat.drafts["music"] == nil, editor.string.isEmpty, !editor.localUndo.canUndo,
          editor === content.find(Composer.Input.self) else { print("FAIL editor reuse"); exit(6) }
    chat.select("general")
    try? await Task.sleep(for: .milliseconds(200))
    guard editor.string == "Example" else { print("FAIL restoring draft"); exit(18) }
    // Row zero is history. The first view in the reuse pool may be the read marker.
    guard let cell = list.view(atColumn: 0, row: index + 1, makeIfNecessary: true) as? MessageCell else { exit(19) }
    cell.replyNow()
    guard let target = chat.replies["general"], target.eventID == chat.posts[index].eventID else {
        print("FAIL reply target")
        exit(20)
    }
    chat.send("general")
    guard chat.posts.last?.text == "Example", chat.drafts["general"] == nil,
          chat.replies["general"] == nil, chat.posts.last?.quote == target else { exit(7) }
    print("PASS room drafts and local reply")
    if let event = chat.posts.last?.eventID {
        chat.react(to: event, key: "👍")
        guard chat.posts.last?.reactions.first?.mine == true else { exit(24) }
        chat.react(to: event, key: "👍")
        guard chat.posts.last?.reactions.isEmpty == true else { exit(25) }
        print("PASS toggle own reaction")
    }
    chat.files["general"] = URL(filePath: "/System/Library/Desktop Pictures/Sonoma.heic")
    try? await Task.sleep(for: .milliseconds(200))
    pressReturn([])
    guard let media = chat.posts.last?.attachment, media.isImage, chat.files["general"] == nil else { exit(26) }
    try? await Task.sleep(for: .milliseconds(200))
    guard let timeline = content.find(NSTableView.self),
          let row = timeline.view(atColumn: 0, row: chat.posts.count, makeIfNecessary: true) as? MessageCell,
          !row.media.isHidden else { print("FAIL media row"); exit(30) }
    var requested: Attachment?
    let save = row.media.download
    row.media.download = { requested = $0 }
    row.media.performClick(nil)
    row.media.download = save
    guard requested == media else { print("FAIL attachment save action"); exit(31) }
    print("PASS Return sends a file and its timeline button requests the correct download")
    chat.chooseSpace("listening")
    guard chat.filtered.count == 2, chat.current?.id == "music" else { exit(27) }
    await checkActivity(chat, table: list)
    chat.chooseSpace(nil)
    guard chat.filtered.count == chat.rooms.count else { exit(28) }
    print("PASS attach without caption and select Spaces")
    for i in 0..<100 {
        chat.select(i.isMultiple(of: 2) ? "design" : "general")
        try? await Task.sleep(for: .milliseconds(18))
    }
    try? await Task.sleep(for: .milliseconds(200))
    let switched = footprint()
    for _ in 0..<25 { await chat.older() }
    try? await Task.sleep(for: .milliseconds(400))
    guard let table = content.find(NSTableView.self), table.numberOfRows == chat.posts.count + 1 else { exit(8) }
    table.scrollRowToVisible(400)
    try? await Task.sleep(for: .milliseconds(100))
    func anchor() -> String? {
        let row = table.rows(in: table.visibleRect).location
        return row > 0 && row <= chat.posts.count ? chat.posts[row-1].id : nil
    }
    // AppKit rounds the clip origin to a backing pixel during a resize.
    let reading = table.visibleRect.minY
    chat.files["general"] = URL(filePath: "/tmp/example.txt")
    try? await Task.sleep(for: .milliseconds(200))
    guard abs(table.visibleRect.minY - reading) <= 1 / window.backingScaleFactor else {
        print("FAIL attachment scroll position")
        exit(32)
    }
    chat.files["general"] = nil
    try? await Task.sleep(for: .milliseconds(200))
    print("PASS attachment preserves position in history")
    for _ in 0..<3 {
        let original = anchor()
        await chat.older()
        try? await Task.sleep(for: .milliseconds(300))
        guard original != nil, anchor() == original, table.numberOfRows == chat.posts.count + 1 else {
            print("FAIL scroll anchor", table.rows(in: table.visibleRect), chat.posts.count)
            exit(9)
        }
    }
    print("PASS scroll anchor on three history pages")
    await checkTimeline(chat, table: table)
    guard let driver = table.delegate as? MessageList.Driver else { exit(43) }
    var heights = [Double]()
    var total: CGFloat = 0
    for _ in 0..<5 {
        let start = CACurrentMediaTime()
        for row in 1..<table.numberOfRows { total += driver.tableView(table, heightOfRow: row) }
        heights.append((CACurrentMediaTime() - start) * 1000)
    }
    print("Height pass median ms", heights.sorted()[2], "checksum", total)
    var samples = [Double]()
    for row in stride(from: 10, through: 1000, by: 5) {
        let now = CACurrentMediaTime()
        table.scrollRowToVisible(row)
        table.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        samples.append((CACurrentMediaTime() - now) * 1000)
        try? await Task.sleep(for: .milliseconds(4))
    }
    print("Footprint MiB: preview \(start), 100 switches \(switched), \(chat.posts.count) messages \(footprint())")
    print("Scroll and layout p95 ms", samples.sorted()[samples.count * 95 / 100])
    exit(0)
}

private func checkPreviewExit(server: String, password: String) async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = Vault(service: "local.matrixmacos.Lattice.test." + UUID().uuidString)
    let probe = Chat(vault: vault, root: root)
    probe.demo()
    await probe.exitPreview()
    guard !probe.joined, !probe.hasSavedSession, !probe.busy else { exit(97) }
    func saveDevice() async throws -> Credentials {
        let client = try await Account.login(server, username: "anna", password: password, root: root)
        try await vault.save(client.credentials)
        return client.credentials
    }
    let saved = try await saveDevice()
    do {
        probe.demo()
        await probe.exitPreview()
        guard probe.account?.credentials.device == saved.device, !probe.preview, probe.hasSavedSession else { exit(98) }
        await probe.end()
        guard try await vault.load() == nil else { exit(99) }
    } catch {
        try? await vault.clear()
        throw error
    }
    print("PASS preview exit offers fresh login or restores the original Matrix device")
}

// A disposable loopback account only. The test never saves the session in the user vault.
private func syncedBenchmark(_ chat: Chat, _ content: NSView, _ preferences: Preferences) async {
    let env = ProcessInfo.processInfo.environment
    guard let password = env["TEST_PASSWORD"], let history = env["TEST_HISTORY"],
          let privateRoom = env["TEST_ROOM"] else { exit(13) }
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    do {
        let client = try await Account.login("http://127.0.0.1:18447", username: "anna",
                                             password: password, root: root)
        chat.begin(client)
        for _ in 0..<200 {
            if chat.rooms.contains(where: { $0.id == history }) && chat.rooms.contains(where: { $0.id == privateRoom }) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard chat.rooms.contains(where: { $0.id == history }), chat.rooms.contains(where: { $0.id == privateRoom }) else { print("FAIL sync"); exit(14) }
        chat.select(history)
        try await Task.sleep(for: .seconds(5))
        guard chat.selected == history, chat.posts.count >= 20, content.find(NSTableView.self) != nil else {
            print("FAIL initial history", chat.posts.count, "selected", chat.selected == history, "room count", chat.rooms.count, "error", chat.roomError)
            exit(15)
        }
        print("PASS synced UI loaded", chat.posts.count, "messages")
        let start = footprint()
        var latencies = [Double]()
        let switches = env["LONG_RUN"] == "1" ? 500 : 100
        for i in 0..<switches {
            let time = CACurrentMediaTime()
            let next = i.isMultiple(of: 2) ? privateRoom : history
            chat.select(next)
            for _ in 0..<200 {
                if chat.active != nil && !chat.posts.isEmpty { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard chat.active != nil, !chat.posts.isEmpty else { print("FAIL switching", i); exit(16) }
            latencies.append((CACurrentMediaTime() - time) * 1000)
            if (i + 1).isMultiple(of: 50) { print(i + 1, "live switches MiB", footprint()) }
        }
        try await Task.sleep(for: .seconds(3))
        print("Synced MiB after 5s", start, "after", switches, "switches", footprint())
        print("Room selection to first event p95 ms", latencies.sorted()[switches * 95 / 100 - 1])
        guard chat.verification.ready else { print("FAIL verification listener"); exit(38) }
        await checkDraftPersistence(chat)
        await checkReconnect(chat)
        if let dir = env["APP_SNAPSHOT"], let window = content.window {
            preferences.pane = .account
            let settings = await settingsWindow(window, open: true)
            try await Task.sleep(for: .milliseconds(500))
            capture(settings, at: dir + "/security.png")
            settings.window?.close()
        }
        await chat.directory?.stop()
        try await client.logout()
        try await client.eraseLocalData()
        try await checkPreviewExit(server: "http://127.0.0.1:18447", password: password)
    } catch { print("FAIL loopback test"); exit(17) }
}


func settingsWindow(_ window: NSWindow, open: Bool) async -> NSView {
    if open {
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: ",", charactersIgnoringModifiers: ",", isARepeat: false, keyCode: 43)!
        guard NSApp.mainMenu?.performKeyEquivalent(with: key) == true else { print("FAIL shortcut"); exit(22) }
        try? await Task.sleep(for: .milliseconds(500))
    }
    guard let view = NSApp.windows.first(where: {
        $0 !== window && $0.isVisible && $0.canBecomeKey && $0.frame.width >= 400
    })?.contentView else { print("FAIL Settings window"); exit(23) }
    return view
}

func capture(_ content: NSView, at path: String) {
    guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { exit(4) }
    content.cacheDisplay(in: content.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]),
          (try? data.write(to: URL(fileURLWithPath: path))) != nil else { exit(5) }
    GridProbes.shared.write(to: String(path.dropLast(4)) + "-layout.json", window: content.bounds.size)
    print("PASS", path)
}
