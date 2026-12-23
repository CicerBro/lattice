import AppKit
import SwiftUI
import LatticeKit

func snapshotPages(_ chat: Chat, _ preferences: Preferences, dir: String, window: NSWindow, content: NSView) async {
    for dark in [false, true] {
        preferences.theme = dark ? .dark : .light
        for page in ["login", "rooms", "nested", "details", "hub", "invites", "find", "edit", "attachment", "comparison", "history", "playback", "settings", "account", "activity", "shortcuts"] {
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
            if page == "playback" {
                let url = URL(filePath: dir).appending(path: "Colour bars.mp4")
                guard FileManager.default.fileExists(atPath: url.path) else { continue }
                await checkPlayback(chat, content: content, video: url,
                                    snapshot: "\(dir)/media-\(dark ? "dark" : "light").png")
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
            if page == "playback" {
                let player = content.find(NSTableView.self).flatMap { ($0.view(atColumn: 0, row: 2, makeIfNecessary: false) as? MessageCell)?.playback }
                guard player?.player != nil else { exit(55) }
                chat.select("general")
                try? await Task.sleep(for: .milliseconds(300))
                guard player?.player == nil else { print("FAIL release playback"); exit(50) }
            }
            if page == "shortcuts" {
                surface.window?.close()
                window.makeKeyAndOrderFront(nil)
                if !dark { await chat.end() }
            }
        }
    }
}
