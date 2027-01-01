import AppKit
import SwiftUI
import LatticeKit

// Sheet fixtures sit inside a full-size window. Don't apply its title-bar inset to a popover.
private func snapshotHost<Content: View>(rootView: Content) -> NSHostingView<Content> {
    let host = NSHostingView(rootView: rootView)
    host.safeAreaRegions = []
    return host
}

func snapshotPages(_ chat: Chat, _ preferences: Preferences, dir: String, window: NSWindow, content: NSView) async {
    for dark in [false, true] {
        preferences.theme = dark ? .dark : .light
        for page in ["login", "devices", "rooms", "folders", "collapsed", "switcher", "threads", "thread", "members", "channels", "voice", "joined", "direct", "tabs", "people", "outside", "favourites", "custom-groups", "no-groups", "nested", "details", "hub", "invites", "discover", "spaces", "no-spaces", "find", "edit", "emoji", "attachment", "viewer", "comparison", "history", "playback", "settings", "sidebar", "account", "activity", "updates", "shortcuts"] {
            preferences.pane = SettingsPane.allCases.first { $0.rawValue.lowercased() == page } ?? .appearance
            if page == "activity" {
                preferences.alerts = .directAndMentions
                preferences.showNotificationPreviews = dark
            }
            var surface = content
            if page == "devices" {
                let sample = """
                [{"device_id":"REMOTE","display_name":"Desktop","last_seen_ip":"2001:0db8:abcd:1234:5678:9abc:def0:1234","last_seen_ts":1780300800000},
                 {"device_id":"LOCAL","last_seen_ip":"192.0.2.10","last_seen_ts":1780304400000},
                 {"device_id":"OTHER","display_name":"Phone"}]
                """
                guard let devices = try? JSONDecoder().decode([AccountDevice].self, from: Data(sample.utf8)) else { exit(101) }
                let form = Form {
                    Section("Devices") { DeviceRows(currentID: "LOCAL", devices: devices) { _ in } }
                }.formStyle(.grouped).frame(width: 496, height: 352)
                surface = snapshotHost(rootView: form)
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "folders" {
                chat.mute(.space("listening"), until: .distantFuture)
                chat.mute(.room("development"), until: .now.addingTimeInterval(900))
                chat.folders.drop("photo", .onto, "listening", in: "spaces", visible: chat.graph.roots.map(\.id))
                let ids = chat.filtered.filter { !$0.isDirect && !$0.isVoice }.map(\.id)
                chat.folders.drop("development", .onto, "design", in: "channels/studio", visible: ids)
                for folder in chat.folders.folders {
                    let rail = folder.scope == "spaces"
                    let target = rail ? "studio" : "general"
                    chat.folders.drop(folder.id.uuidString, .before, target, in: folder.scope, visible: [target, folder.id.uuidString])
                }
                for folder in chat.folders.folders {
                    chat.folders.rename(folder.id, to: folder.scope == "spaces" ? "Clubs" : "Projects")
                }
            }
            if page == "collapsed" {
                for folder in chat.folders.folders { chat.folders.toggle(folder.id) }
            }
            if page == "switcher" {
                chat.mute(.space("listening"), until: nil)
                chat.mute(.room("development"), until: nil)
                chat.folders = SidebarFolders()
                surface = snapshotHost(rootView: RoomSwitcher(chat: chat).environment(preferences))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "threads", let room = chat.current {
                surface = snapshotHost(rootView: ThreadBrowser(chat: chat, room: room)
                    .background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "thread" {
                guard let root = chat.posts.first(where: { $0.threadCount > 0 }) else { exit(60) }
                chat.drafts["general"] = "Draft in the room"
                chat.openThread(root)
                guard chat.threadRoot == root.eventID, chat.drafts[chat.draftKey("general")] == nil else { exit(61) }
            }
            if page == "members" {
                chat.closeThread()
                guard chat.threadRoot == nil, chat.drafts["general"] == "Draft in the room" else { exit(62) }
                chat.drafts["general"] = nil
                chat.select("design", inNewTab: true)
                guard chat.members.people.count == 4, chat.members.typists == ["@jules:studio.local"] else { exit(70) }
                chat.showingMembers = true
            }
            if page == "channels", let space = chat.space {
                let form = VoiceRoomSheet(chat: chat, space: space)
                surface = snapshotHost(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "voice" {
                chat.showingMembers = false
                chat.select("studio-lounge", inNewTab: true)
                guard chat.current?.isVoice == true else { exit(64) }
            }
            if page == "joined", let current = chat.current {
                chat.voice.join(current, in: chat, video: false)
            }
            if page == "direct" {
                await chat.voice.leave()
                chat.showingMembers = false
                chat.chooseSpace(nil)
                chat.select("mira-direct")
                guard chat.current?.isDirect == true, chat.members.people.count == 2,
                      chat.members.typists.isEmpty else { exit(63) }
            }
            let previousTabs = chat.tabIDs
            if page == "tabs" {
                for room in chat.rooms where !previousTabs.contains(room.id) {
                    chat.select(room.id, inNewTab: true)
                }
                guard chat.roomTabs.count == chat.rooms.count else { exit(127) }
            }
            if page == "people" { chat.chooseScope(.people) }
            if page == "outside" {
                chat.chooseScope(.outside)
                guard chat.filtered.map(\.id) == ["book-club"] else { exit(141) }
            }
            if page == "favourites" { chat.chooseScope(.favourites) }
            if page == "custom-groups" {
                preferences[shows: .home] = false
                preferences[shows: .outside] = false
            }
            if page == "no-groups" {
                preferences[shows: .people] = false
                preferences[shows: .favourites] = false
            }
            if page == "nested" {
                for group in SidebarGroup.allCases { preferences[shows: group] = true }
                chat.chooseSpace("lab")
                guard chat.filtered.count == 2, chat.graph.parents(of: "lab").first?.id == "studio" else { exit(46) }
            }
            if page == "details" { chat.chooseSpace("studio"); chat.select("general") }
            if page == "details", let room = chat.current {
                let form = RoomDetails(chat: chat, room: room)
                surface = snapshotHost(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if ["hub", "invites", "discover", "spaces", "no-spaces"].contains(page) {
                let sample = page == "no-spaces" ? Chat() : chat
                if page == "no-spaces" { sample.preview = true }
                let task: RoomTask = switch page {
                case "hub": .direct
                case "discover": .discover
                case "invites": .invites
                default: .spaces
                }
                let form = RoomHub(chat: sample, initial: task)
                surface = snapshotHost(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "find" {
                chat.find = RoomFind()
                chat.find?.query = "HILLS"
            } else { chat.find = nil }
            if page == "edit", let post = chat.posts.last {
                let form = MessageChangeSheet(chat: chat, change: MessageChange(post: post, deleting: false))
                surface = snapshotHost(rootView: form.background(Color(nsColor: .windowBackgroundColor)))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "emoji" {
                let picker = EmojiPicker(reactions: chat.posts.first { !$0.reactions.isEmpty }?.reactions ?? []) { _ in }
                surface = snapshotHost(rootView: picker.background(Ink.box))
                surface.frame.size = surface.fittingSize
                content.addSubview(surface)
            }
            if page == "attachment" {
                let draft = URL(filePath: dir).appending(path: "Cover notes.txt")
                guard (try? Data("Green hills".utf8).write(to: draft)) != nil else { exit(29) }
                chat.files["general"] = draft
            }
            if page == "viewer" {
                await checkViewer(chat, window: window, content: content, dir: dir, dark: dark, portrait: false)
                await checkViewer(chat, window: window, content: content, dir: dir, dark: dark, portrait: true)
                continue
            }
            if page == "comparison" {
                let sample = VerificationPanel(model: chat.verification,
                    phase: .comparing(["🐈", "🌵", "🚀", "🎸", "☂️", "🍎", "🚲"]), canRequest: false)
                surface = snapshotHost(rootView: sample.padding(20).frame(width: 496, height: 224)
                    .background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, dark ? .dark : .light))
                surface.frame = NSRect(x: 0, y: 0, width: 496, height: 224)
                window.contentView?.addSubview(surface)
            }
            if page == "history" {
                chat.files["general"] = nil
                chat.posts[chat.posts.count - 1].missingSession = "sample"
                chat.posts[chat.posts.count - 1].text = "Message key unavailable on this device."
            }
            if page == "playback" {
                let url = URL(filePath: dir).appending(path: "Colour bars.mp4")
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                await checkPlayback(chat, content: content, video: url,
                                    snapshot: "\(dir)/media-\(dark ? "dark" : "light").png")
            }
            if page == "settings" {
                chat.files["general"] = nil
                surface = await settingsWindow(window, open: true)
            } else if preferences.pane != .appearance {
                if page == "sidebar" { preferences[shows: .outside] = false }
                surface = await settingsWindow(window, open: false)
            }
            if page == "rooms" {
                preferences.alerts = .directAndMentions
                chat.demo()
            }
            try? await Task.sleep(for: .milliseconds(480))
            if page == "custom-groups" {
                guard chat.scope == .favourites, preferences.visibleGroups == [.favourites, .people] else { exit(142) }
            }
            if page == "no-groups" {
                guard chat.scope == .home, chat.selected == "general", preferences.visibleGroups.isEmpty,
                      chat.filtered == chat.rooms else { exit(143) }
                print("PASS hiding the active group preserves the conversation and restores all rooms")
            }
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
            if page == "rooms" {
                guard let table = content.find(NSTableView.self),
                      let cell = table.view(atColumn: 0, row: chat.posts.count, makeIfNecessary: false) as? MessageCell,
                      let receipts = cell.receipts, receipts.frame.minX > cell.body.frame.maxX,
                      receipts.trackingAreas.contains(where: { $0.options.contains([.cursorUpdate, .inVisibleRect]) }),
                      [CGFloat(8), receipts.bounds.midX, receipts.bounds.maxX - 8].allSatisfy({ x in
                          cell.hitTest(receipts.convert(NSPoint(x: x, y: 12), to: cell.superview)) === receipts
                      })
                else { print("FAIL read receipt placement"); exit(130) }
                receipts.performClick(nil)
                try? await Task.sleep(for: .milliseconds(350))
                guard let card = receipts.popover, card.isShown, let view = card.contentViewController?.view
                else { print("FAIL read receipt popover"); exit(131) }
                capture(view, at: "\(dir)/readers-\(dark ? "dark" : "light").png")
                card.close()
                await checkGroupedMessages(chat, table: table) { stage in
                    capture(content, at: "\(dir)/grouped-\(stage)-\(dark ? "dark" : "light").png")
                }
            }
            if ["devices", "edit", "switcher", "emoji", "threads", "channels", "comparison", "details", "hub", "invites", "discover", "spaces", "no-spaces"].contains(page) { surface.removeFromSuperview() }
            if page == "tabs" {
                chat.select("mira-direct")
                for id in chat.tabIDs where !previousTabs.contains(id) { chat.closeTab(id) }
            }
            if page == "playback" {
                let player = content.find(NSTableView.self).flatMap { ($0.view(atColumn: 0, row: 2, makeIfNecessary: false) as? MessageCell)?.playback }
                guard player?.player != nil else { exit(55) }
                chat.select("general")
                try? await Task.sleep(for: .milliseconds(300))
                guard player?.player == nil else { print("FAIL release playback"); exit(50) }
            }
            if page == "sidebar" { preferences[shows: .outside] = true }
            if page == "shortcuts" {
                surface.window?.close()
                window.makeKeyAndOrderFront(nil)
                if !dark { await chat.end() }
            }
        }
    }
}

private func checkViewer(_ chat: Chat, window: NSWindow, content: NSView, dir: String, dark: Bool, portrait: Bool) async {
    // Click the actual attachment to catch a sheet stuck at its loading size.
    let file = URL(filePath: dir).appending(path: portrait ? "Sidebar.png" : "Conversation.png")
    let strip = portrait ? content.bounds.divided(atDistance: content.bounds.height / 3, from: .minXEdge).slice
                         : content.bounds.divided(atDistance: content.bounds.width / 4, from: .maxYEdge).slice
    guard let bitmap = content.bitmapImageRepForCachingDisplay(in: strip) else { exit(4) }
    content.cacheDisplay(in: strip, to: bitmap)
    guard let data = bitmap.representation(using: .png, properties: [:]),
          (try? data.write(to: file)) != nil else { exit(5) }
    let last = chat.posts.count - 1
    let previous = chat.posts[last].attachment
    chat.posts[last].attachment = Attachment(local: file)
    try? await Task.sleep(for: .milliseconds(250))
    guard let table = content.find(NSTableView.self),
          let cell = table.view(atColumn: 0, row: last + 1, makeIfNecessary: true) as? MessageCell else { exit(144) }
    cell.media.performClick(nil)

    let original = window.frame
    for compact in portrait ? [false] : [false, true] {
        if compact { window.setContentSize(NSSize(width: 840, height: 600)) }
        func fits(_ size: CGSize) -> Bool {
            guard size.width <= content.bounds.width, size.height <= content.bounds.height else { return false }
            if portrait { return size.height > content.bounds.height * 0.8 && size.width < size.height / 2 }
            return size.width > content.bounds.width * 0.8 && (0...96).contains(size.height - size.width / 4)
        }
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(100))
            if let viewer = window.attachedSheet?.contentView, fits(viewer.bounds.size) { break }
        }
        try? await Task.sleep(for: .milliseconds(250))
        guard let viewer = window.attachedSheet?.contentView, fits(viewer.bounds.size) else {
            print("FAIL image viewer", file.lastPathComponent, content.bounds.size, window.attachedSheet?.contentView?.bounds.size as Any)
            exit(144)
        }
        let name = portrait ? "viewer-portrait" : compact ? "viewer-compact" : "viewer"
        capture(viewer, at: "\(dir)/\(name)-\(dark ? "dark" : "light").png")
    }
    chat.viewedImage = nil
    chat.posts[last].attachment = previous
    try? await Task.sleep(for: .milliseconds(350))
    window.setFrame(original, display: true)
}
