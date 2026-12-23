import Foundation
import LatticeKit

// Called only by the disposable loopback benchmark, after timing room switches.
func checkDraftPersistence(_ chat: Chat) async {
    guard let room = chat.selected, let account = chat.account,
          let original = chat.posts.compactMap(\.reference).first else { exit(90) }
    chat.drafts[room] = "A"
    chat.replies[room] = original
    chat.drafts[room] = "An unfinished reply"
    guard chat.hasPendingDrafts else { print("FAIL draft not queued"); exit(91) }
    await chat.flushDrafts()

    let restored = Chat()
    restored.account = account
    restored.restoreDraft(for: room)
    for _ in 0..<100 where restored.draftStorage.loading.contains(room) {
        try? await Task.sleep(for: .milliseconds(16))
    }
    guard restored.drafts[room] == "An unfinished reply", restored.replies[room]?.eventID == original.eventID,
          !restored.hasPendingDrafts else { print("FAIL draft restoration"); exit(92) }

    chat.drafts[room] = nil
    chat.replies[room] = nil
    await chat.flushDrafts()
    do {
        guard try await account.draft(in: room) == nil else { exit(93) }
    } catch { print("FAIL draft clear"); exit(94) }
    print("PASS coalesced composer edits, quit flush, reply restore and clearing")
}
