import LatticeKit
import Foundation

func require(_ condition: Bool, _ info: String) {
    guard condition else {
        print("FAIL " + info)
        exit(1)
    }
    print("PASS " + info)
}

try checkDeviceAddresses()
try checkFolders()
try checkMentions()
checkFormatting()
checkRoomPreviews()
checkPresence()
checkReadReceipts()

let cycle = SpaceGraph([Community("a", "One", ["b"]), Community("b", "Two", ["a", "r"])])
require(cycle.roots.count == 1 && cycle.rooms(in: "a") == ["r"] && cycle.rooms(in: "b") == ["r"], "Space cycles terminate")
let nested = SpaceGraph([Community("root", "Top", ["a", "shared", "outside"]),
                         Community("a", "Middle", ["b", "shared"]), Community("b", "Bottom", ["shared", "deep"])])
require(nested.rooms(in: "a") == ["shared", "deep"] && nested.rooms(in: "root") == ["shared", "deep", "outside"],
        "nested Space actions include each descendant once and exclude siblings")

var list: [Int?] = []
list.apply([.replace([2, nil, 4]), .insert(0, 1), .set(2, 3), .append([5]), .remove(0), .pop])
require(list == [2, 3, 4], "preserve invisible slots during history and edits")
list.apply([.trim(1), .append([6]), .replace([])])
require(list.isEmpty, "clear and truncate")
for input in ["", "http://example.org", "https://a@b", "https://a#b", "file:///test"] {
    require((try? serverURL(input)) == nil, "reject invalid server " + input)
}
require(try serverURL(" matrix.org ") == "https://matrix.org", "HTTPS by default")

@discardableResult
func waitForRoom(_ sync: DirectorySync, id: String) async -> [Channel] {
    var channels = [Channel]()
    var spaces = [Community]()
    for await change in sync.updates {
        switch change {
        case .list(let edits):
            channels.apply(edits)
        case .spaces(let edits): spaces.apply(edits)
        case .status(let status): print(status)
        }
        if channels.contains(where: { $0.id == id }) {
            if id == ProcessInfo.processInfo.environment["TEST_HISTORY"] {
                let graph = SpaceGraph(spaces)
                guard let studio = graph.roots.first(where: { $0.title == "Studio" }),
                      let sub = graph.children(studio.id).first(where: { $0.title == "Projects" }),
                      let archive = graph.children(sub.id).first(where: { $0.title == "Archive" }),
                      archive.members.contains(id) else { continue }
                require(graph.rooms(in: studio.id).contains(id) && graph.parents(of: archive.id).first == sub,
                        "three joined Space levels and parent navigation")
                require(!spaces.contains { $0.members.contains(ProcessInfo.processInfo.environment["TEST_ROOM"]!) },
                        "Space includes history and excludes private")
            }
            return channels
        }
    }
    return channels
}

func loginAndClose(server: String, password: String, root: URL) async throws -> Data {
    let a = try await Account.login(server, username: "anna", password: password, root: root)
    try await prepareRestoredDraft(a, room: ProcessInfo.processInfo.environment["TEST_ROOM"]!)
    return try JSONEncoder().encode(a.credentials)
}

func verify() async throws {
    let env = ProcessInfo.processInfo.environment
    guard let password = env["TEST_PASSWORD"], let room = env["TEST_ROOM"], let history = env["TEST_HISTORY"] else { return }
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let server = "http://127.0.0.1:18447"
    let saved = try await loginAndClose(server: server, password: password, root: root)
    let creds = try JSONDecoder().decode(Credentials.self, from: saved)
    let vault = Vault(service: "local.matrixmacos.Lattice.test." + UUID().uuidString)
    try await vault.save(creds)
    do {
        try await vault.save(creds)
        require(false, "duplicate session must not overwrite the original")
    } catch SessionStorageError.alreadySaved {
        require(try await vault.load()?.device == creds.device, "duplicate Keychain item preserves the original device")
    }
    let loaded = try await vault.load()
    try await vault.clear()
    require(try await vault.load() == nil, "isolated Keychain cleanup")
    guard let loaded else { throw Problem.noSecrets }
    let a = try await Account.restore(loaded, root: root)
    let b = try await Account.login(server, username: "ben", password: password, root: root)
    guard let url = await a.avatarURL(), let thumbnail = try await a.avatar(url) else { throw Problem.noSecrets }
    require(thumbnail.width <= 96 && thumbnail.height <= 96, "authenticated avatar thumbnail")
    let first = try await a.sync(includePreviews: { true })
    let second = try await b.sync(includePreviews: { true })
    var directory = await waitForRoom(first, id: history)
    var inbox = await waitForRoom(second, id: room)
    print("PASS Keychain session restore and room sync")
    require(directory.contains { $0.id == history && $0.canInvite && $0.canRename && $0.canSetTopic },
            "creator can manage room metadata")
    try await first.subscribe(history)
    try await checkDiscovery(a)
    let archive = try await a.open(history)
    var posts = [TimelineSlot]()
    for await edits in archive.updates {
        posts.apply(edits)
        if posts.visiblePosts.last?.text == "64" { break }
    }
    let before = posts.count
    _ = try await archive.older()
    for await edits in archive.updates {
        posts.apply(edits)
        if posts.count > before { break }
    }
    require(posts.count > before, "history pagination")
    try await checkRoomAlerts(a, room: history)
    try await queueChecks(a, room: history)
    try await first.subscribe(room)
    try await second.subscribe(room)
    let writer = try await a.open(room)
    let reader = try await b.open(room)
    require(writer.encrypted && reader.encrypted, "encrypted room")
    let text = UUID().uuidString
    try await writer.send(text, mentioning: [b.credentials.user])
    var messages = [TimelineSlot]()
    for await edits in reader.updates {
        messages.apply(edits)
        if messages.visiblePosts.contains(where: { $0.text == text && $0.sender == creds.user }) { break }
    }
    require(messages.visiblePosts.contains(where: { $0.text == text }), "decrypted on second account")
    guard let target = messages.visiblePosts.first(where: { $0.text == text })?.eventID else {
        throw Problem.noRoom
    }
    for await change in second.updates {
        guard case let .list(diff) = change else { continue }
        inbox.apply(diff)
        if let updated = inbox.first(where: { $0.id == room }) {
            if updated.unread > 0 && updated.mentions > 0 { break }
        }
    }
    require(inbox.contains { $0.id == room && $0.unread > 0 && $0.unreadNotifications > 0 && $0.mentions > 0 },
            "encrypted unread, notification and mention counts")
    let notified = await waitForAlert(second) {
        $0.event == target && $0.room == room && $0.mention && !$0.isDirect && $0.title == "Private" &&
        $0.body(showPreview: true) == "Anna Smith: " + text && $0.body(showPreview: false) == "You were mentioned"
    }
    require(notified, "encrypted room mention shows the sender only with previews enabled")
    try await checkMembers(a, b, room: room)
    try await draftChecks(a, room: room, target: target)
    require(await b.markAsRead([room], share: false) == 0, "mark room read with a private receipt")
    for await change in second.updates {
        guard case let .list(diff) = change else { continue }
        inbox.apply(diff)
        if inbox.contains(where: { $0.id == room && !$0.hasUnread }) { break }
    }
    require(inbox.contains { $0.id == room && !$0.hasUnread }, "private receipt clears unread, notifications and mentions")
    let reply = UUID().uuidString
    try await reader.send("**\(reply)**", replyingTo: target)
    var echoed = [TimelineSlot]()
    for await edits in writer.updates {
        echoed.apply(edits)
        if let answer = echoed.visiblePosts.first(where: { $0.text.contains(reply) }) {
            require(answer.quote?.eventID == target, "encrypted reply references the original event")
            require(answer.formatting?.runs.contains { $0.style.contains(.stronglyEmphasized) && $0.text.contains(reply) } == true,
                    "encrypted Markdown rendered from Matrix HTML")
            break
        }
    }
    guard let original = echoed.visiblePosts.first(where: { $0.text.contains(reply) }),
          let replyID = original.eventID else { throw Problem.noRoom }
    let recipients = echoed.visiblePosts.first { $0.eventID == target }?.readers
    require(recipients == [MessageReader(b.credentials.user, date: nil)] && original.readers.isEmpty,
            "remote reply advances the reader to our preceding message without an inferred time")
    let revised = UUID().uuidString
    try await reader.editMessage(replyID, text: revised)
    for await edits in writer.updates {
        echoed.apply(edits)
        if echoed.visiblePosts.contains(where: { $0.eventID == replyID && $0.edited && $0.text.contains(revised) }) { break }
    }
    print("PASS remote encrypted edit")
    try await reader.removeMessage(replyID)
    for await edits in writer.updates {
        echoed.apply(edits)
        if echoed.visiblePosts.contains(where: { $0.id == original.id && $0.text == "Message removed" }) { break }
    }
    print("PASS remote redaction")
    for adding in [true, false] {
        let started = Date()
        try await reader.react(target, key: "🎯")
        for await edits in writer.updates {
            echoed.apply(edits)
            guard let post = echoed.visiblePosts.first(where: { $0.eventID == target }) else { continue }
            let reaction = post.reactions.first { $0.key == "🎯" }
            if (reaction != nil) == adding {
                if let reaction {
                    require(reaction.count == 1 && !reaction.mine, "one remote reaction")
                    require(reaction.senders[b.credentials.user].map { abs($0.timeIntervalSince(started)) < 60 } == true,
                            "remote reaction preserves sender and timestamp")
                }
                print("PASS remote reaction", adding ? "add" : "remove")
                break
            }
        }
    }
    for name in ["notes.txt", "sample.png", "sample.aiff"] {
        let url = root.appending(path: name)
        let bytes = name == "notes.txt" ? Data("Attachment test".utf8) :
            try Data(contentsOf: URL(fileURLWithPath: name == "sample.aiff" ? "/System/Library/Sounds/Glass.aiff" : "sample.png"))
        try bytes.write(to: url)
        try await writer.upload(url, caption: "Look here", replyingTo: target)
        for await edits in reader.updates {
            messages.apply(edits)
            guard let post = messages.visiblePosts.first(where: { $0.attachment?.name == name }),
                  let media = post.attachment else { continue }
            require(post.text.contains("Look here") && post.quote?.eventID == target, "attachment caption and reply")
            if name == "sample.aiff" {
                let source = try await media.playback(account: b)
                try withExtendedLifetime(source) {
                    require(try Data(contentsOf: source.url) == bytes, "decrypted playback file")
                }
            }
            let copy = root.appending(path: "copy-" + name)
            try await media.save(to: copy, account: b)
            require(try Data(contentsOf: copy) == bytes, "encrypted byte-for-byte transfer of " + name)
            if name == "sample.png" {
                require(try await media.preview(account: b) != nil, "decrypted image preview")
                require(try await media.displayImage(account: b).width > 0, "decrypted image viewer")
            }
            break
        }
    }
    guard let last = messages.visiblePosts.compactMap(\.receiptID).last else { throw Problem.noRoom }
    try await reader.read(through: last, share: true)
    for await edits in writer.updates {
        echoed.apply(edits)
        if echoed.visiblePosts.contains(where: { $0.receiptID == last && $0.readers.first?.id == b.credentials.user }) { break }
    }
    let readers = echoed.visiblePosts.first { $0.receiptID == last }?.readers ?? []
    require(readers.map(\.id) == [b.credentials.user] && readers.first?.date != nil, "remote reader and receipt time")
    try await checkThreads(a, b, room: room, rootID: target)
    let security = await b.security()
    require(security.canSetUp, "new account can set up recovery")
    let recoveryKey = try await b.setUpRecovery()
    require(!recoveryKey.isEmpty, "created recovery key")
    let enabled = await b.security()
    require(enabled.hasBackup == true && !enabled.canSetUp, "existing backup protected")
    let recovering = try await Account.login(server, username: "ben", password: password, root: root)
    try await b.setFavourite(room, value: true)
    for await change in second.updates {
        guard case let .list(diff) = change else { continue }
        inbox.apply(diff)
        if inbox.contains(where: { $0.id == room && $0.favourite }) { break }
    }
    print("PASS favourite reflected in room updates")
    let recoverySync = try await recovering.sync()
    var favourites = await waitForRoom(recoverySync, id: room)
    if !favourites.contains(where: { $0.id == room && $0.favourite }) {
        for await change in recoverySync.updates {
            guard case let .list(diff) = change else { continue }
            favourites.apply(diff)
            if favourites.contains(where: { $0.id == room && $0.favourite }) { break }
        }
    }
    require(favourites.contains { $0.id == room && $0.favourite }, "favourite restored on a new device")
    try await recovering.setFavourite(room, value: false)
    require(!(await recovering.security()).canSetUp, "second device cannot replace recovery")
    do {
        try await recovering.recover("invalid")
        require(false, "invalid recovery key accepted")
    } catch { print("PASS wrong recovery key rejected") }
    try await recoverySync.subscribe(room)
    let restoredTimeline = try await recovering.open(room)
    var restoredPosts = [TimelineSlot]()
    _ = try await restoredTimeline.older()
    for await batch in restoredTimeline.updates {
        restoredPosts.apply(batch)
        if restoredPosts.visiblePosts.contains(where: \.needsKeys) { break }
    }
    require(!restoredPosts.visiblePosts.contains { $0.text == text }, "password login alone lacks old keys")
    try await recovering.recover(recoveryKey)
    let recovered = await recovering.security()
    require(recovered.trust == .verified && recovered.recovery == .enabled, "recovered keys and trust")
    restoredTimeline.retryDecryption(restoredPosts.visiblePosts)
    for await batch in restoredTimeline.updates {
        restoredPosts.apply(batch)
        if restoredPosts.visiblePosts.contains(where: { $0.text == text }) { break }
    }
    require(restoredPosts.visiblePosts.contains { $0.text == text }, "new device reads pre-recovery encrypted history")
    await recoverySync.stop()
    try await recovering.logout()
    let candidate = try await Account.login(server, username: "ben", password: password, root: root)
    let candidateSync = try await candidate.sync()
    await waitForRoom(candidateSync, id: room)
    try await verifyDevices(b, new: candidate)
    await candidateSync.stop()
    try await checkProfile(b, other: candidate, password: password)
    try await checkRooms(first, entries: &directory, recipient: a, creator: b)
    try await checkVoiceRooms(b, member: a, sync: second, entries: &inbox)
    await first.stop()
    await second.stop()
    try await a.logout()
    try await b.logout()
}
do { try await verify() } catch { print("FAIL loopback check", type(of: error)); exit(1) }
