import AppKit
import SwiftUI
import LatticeKit

private extension NSView {
    func find<T: NSView>(_ type: T.Type) -> T? {
        if let match = self as? T { return match }
        for child in subviews {
            if let match = child.find(type) { return match }
        }
        return nil
    }
}

private func footprint() -> Int {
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
    guard test.theme == .dark, test.alerts == .off, !test.publicReceipts, test.showRoomAvatars, test.showTopics else { exit(21) }
    test.alerts = .mentions
    test.publicReceipts = true
    test.theme = .light
    test.showRoomAvatars = false
    test.showTopics = false
    let restored = Preferences(store: store)
    store.removePersistentDomain(forName: suite)
    guard restored.theme == .light, restored.alerts == .mentions, restored.publicReceipts, !restored.showRoomAvatars, !restored.showTopics else { exit(37) }
    print("PASS dark default and saved appearance preferences")
    for dark in [false, true] {
        preferences.theme = dark ? .dark : .light
        for page in ["login", "rooms", "nested", "details", "hub", "invites", "find", "edit", "attachment", "comparison", "history", "settings", "account", "activity", "shortcuts"] {
            preferences.pane = SettingsPane.allCases.first { $0.rawValue.lowercased() == page } ?? .appearance
            var surface = content
            if page == "nested" {
                chat.chooseSpace("lab")
                guard chat.filtered.count == 2, chat.graph.parents(of: "lab").first?.id == "studio" else { exit(46) }
            }
            if page == "details" { chat.chooseSpace("studio"); chat.select("general") }
            if page == "details", let room = chat.current {
                let form = RoomDetails(chat: chat, room: room)
                surface = NSHostingView(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "hub" || page == "invites" {
                let form = RoomHub(chat: chat, initial: page == "hub" ? .direct : .invites)
                surface = NSHostingView(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "find" {
                chat.find = RoomFind()
                chat.find?.query = "HILLS"
            } else { chat.find = nil }
            if page == "edit", let post = chat.posts.last {
                let form = MessageChangeSheet(chat: chat, change: MessageChange(post: post, deleting: false))
                surface = NSHostingView(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "attachment" {
                let draft = URL(filePath: dir).appending(path: "Cover notes.txt")
                guard (try? Data("Green hills".utf8).write(to: draft)) != nil else { exit(29) }
                chat.files["general"] = draft
            }
            if page == "comparison" {
                let sample = VerificationPanel(model: chat.verification,
                    phase: .comparing(["🐈", "🌵", "🚀", "🎸", "☂️", "🍎", "🚲"]), canRequest: false)
                surface = NSHostingView(rootView: sample.padding(20).frame(width: 496, height: 224)
                    .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light))
                surface.frame = NSRect(x: 0, y: 0, width: 496, height: 224)
                window.contentView?.addSubview(surface)
            }
            if page == "history" {
                chat.files["general"] = nil
                chat.posts[chat.posts.count - 1].missingSession = "sample"
                chat.posts[chat.posts.count - 1].text = "Message key unavailable on this device."
            }
            if page == "settings" {
                chat.files["general"] = nil
                surface = await settingsWindow(window, open: true)
            } else if page == "account" || page == "activity" || page == "shortcuts" {
                surface = await settingsWindow(window, open: false)
            }
            if page == "rooms" { chat.demo() }
            try? await Task.sleep(for: .milliseconds(480))
            if page == "find" {
                guard let find = chat.find, find.matches.count == 2, let current = find.current,
                      let list = content.find(NSTableView.self),
                      (list.delegate as? MessageList.Driver)?.match == current else { exit(44) }
                find.move(1)
                guard find.current != current else { exit(45) }
                find.move(-1)
                print("PASS case-insensitive message search and jump")
            }
            let content = surface
            content.layoutSubtreeIfNeeded()
            if page == "attachment", let table = content.find(NSTableView.self),
               table.bounds.height - table.visibleRect.maxY > 2 {
                print("FAIL attachment obscures latest message")
                exit(33)
            }
            capture(content, at: "\(dir)/\(page)-\(dark ? "dark" : "light").png")
            if ["edit", "comparison", "details", "hub", "invites"].contains(page) { surface.removeFromSuperview() }
            if page == "shortcuts" {
                surface.window?.close()
                window.makeKeyAndOrderFront(nil)
                if !dark { await chat.end() }
            }
        }
    }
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
    window.makeFirstResponder(editor)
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
    chat.chooseSpace("music")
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
            if chat.rooms.count == 2 { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard chat.rooms.count == 2 else { print("FAIL sync"); exit(14) }
        chat.select(history)
        try await Task.sleep(for: .seconds(5))
        guard chat.posts.count >= 20, content.find(NSTableView.self) != nil else {
            print("FAIL initial history", chat.posts.count)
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
    } catch { print("FAIL loopback test"); exit(17) }
}


private func settingsWindow(_ window: NSWindow, open: Bool) async -> NSView {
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

private func capture(_ content: NSView, at path: String) {
    guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { exit(4) }
    content.cacheDisplay(in: content.bounds, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]),
          (try? data.write(to: URL(fileURLWithPath: path))) != nil else { exit(5) }
    GridProbes.shared.write(to: String(path.dropLast(4)) + "-layout.json", window: content.bounds.size)
    print("PASS", path)
}
