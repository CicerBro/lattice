import Foundation
import LatticeKit

func prepareRestoredDraft(_ account: Account, room: String) async throws {
    let sync = try await account.sync()
    await waitForRoom(sync, id: room)
    try await account.saveDraft(MessageDraft("Before relaunch"), in: room)
    await sync.stop()
}

func draftChecks(_ account: Account, room: String, target: String) async throws {
    require(try await account.draft(in: room) == MessageDraft("Before relaunch"),
            "draft survives encrypted session restoration")
    let reply = MessageDraft("Reply\nwith emoji ☕️", replyingTo: target)
    let thread = MessageDraft("Separate thread draft")
    try await account.saveDraft(reply, in: room)
    try await account.saveDraft(thread, in: room, thread: target)
    require(try await account.draft(in: room) == reply, "draft preserves original reply target")
    require(try await account.draft(in: room, thread: target) == thread, "thread draft isolated from room")
    try await account.saveDraft(MessageDraft(""), in: room)
    try await account.saveDraft(MessageDraft(""), in: room, thread: target)
    require(try await account.draft(in: room) == nil, "cleared room draft")
    require(try await account.draft(in: room, thread: target) == nil, "cleared thread draft")
}

func queueChecks(_ account: Account, room: String) async throws {
    let conversation = try await account.open(room)
    try account.setSendingEnabled(false, in: room)
    defer { try? account.setSendingEnabled(true, in: room) }
    let discard = UUID().uuidString
    let retry = UUID().uuidString
    try await conversation.send(discard)
    try await conversation.send(retry)
    var posts = [TimelineSlot]()
    var removed = false
    for await batch in conversation.updates {
        posts.apply(batch)
        let visible = posts.visiblePosts
        if !removed, let transaction = visible.first(where: { $0.text == discard })?.pendingTransactionID {
            removed = try await conversation.discardSend(transaction: transaction)
            require(removed, "discard pending send by transaction ID")
            try account.setSendingEnabled(true, in: room)
        }
        if removed, visible.contains(where: { $0.text == retry && $0.eventID != nil }) {
            require(!visible.contains { $0.text == discard }, "resume room send queue excluding discarded message")
            try await checkParkedSend(account, room: room)
            return
        }
    }
    throw Problem.noRoom
}

private func checkParkedSend(_ account: Account, room: String) async throws {
    // Synapse rejects messages larger than the Matrix event limit. Exercise
    // the real failed-event path without disconnecting the local server.
    let timeline = try await account.open(room)
    let text = String(repeating: "a", count: 70_000)
    try await timeline.send(text)
    var posts = [TimelineSlot]()
    var retried: String?
    for await batch in timeline.updates {
        posts.apply(batch)
        guard let item = posts.visiblePosts.first(where: { $0.text == text }),
              let transaction = item.failedTransactionID else { continue }
        require(item.failureIsRecoverable == false, "server rejection parks a failed send")
        if let retried {
            require(transaction == retried, "retry reuses the original transaction")
            require(try await timeline.discardSend(transaction: transaction), "discard rejected send")
            return
        }
        require(try await timeline.retrySend(transaction: transaction), "retry failed send")
        retried = transaction
    }
    throw Problem.noRoom
}
