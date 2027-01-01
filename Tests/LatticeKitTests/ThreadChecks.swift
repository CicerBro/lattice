import Foundation
import LatticeKit

private func waitForThread(_ conversation: Conversation,
                           until matches: @escaping @Sendable ([Post]) -> Bool) async -> Bool {
    await withTaskGroup(of: Bool.self) { tasks in
        tasks.addTask {
            var slots = [TimelineSlot]()
            for await edits in conversation.updates {
                slots.apply(edits)
                if matches(slots.visiblePosts) { return true }
            }
            return false
        }
        tasks.addTask {
            try? await Task.sleep(for: .seconds(8))
            return false
        }
        defer { tasks.cancelAll() }
        return await tasks.next() ?? false
    }
}

func checkThreads(_ a: Account, _ b: Account, room: String, rootID: String) async throws {
    let main = try await b.open(room)
    _ = try await main.older()
    let write = try await a.open(room, threadRoot: rootID)
    let read = try await b.open(room, threadRoot: rootID)
    let text = UUID().uuidString
    try await write.send(text)
    require(await waitForThread(read) { rows in
        rows.contains { $0.threadRoot == rootID && $0.text == text } &&
            rows.contains { $0.eventID == rootID }
    }, "encrypted thread delivers root and reply to second account")
    require(await waitForThread(main) { rows in
        rows.contains { $0.eventID == rootID && $0.threadCount > 0 } &&
            !rows.contains { $0.text == text }
    }, "main room shows thread count without inline replies")
    let listing = try await ThreadDirectory(b, room: room).loadMore()
    require(listing.items.contains { $0.id == rootID && $0.count > 0 }, "discover encrypted thread in the room browser")
    let reopened = try await b.open(room, threadRoot: rootID)
    require(await waitForThread(reopened) { rows in
        rows.contains { $0.text == text && $0.threadRoot == rootID }
    }, "reopening the thread loads previously sent replies")
    let response = UUID().uuidString
    try await reopened.send(response, replyingTo: rootID)
    let file = URL(fileURLWithPath: "sample.png")
    try await reopened.upload(file, caption: "Thread file", replyingTo: nil)
    require(await waitForThread(write) { rows in
        rows.contains { $0.text.contains(response) && $0.threadRoot == rootID && $0.quote?.eventID == rootID } &&
        rows.contains { $0.attachment?.name == "sample.png" && $0.threadRoot == rootID }
    }, "threaded quote and media stay in the thread")
}
