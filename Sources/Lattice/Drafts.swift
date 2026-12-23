import Foundation
import LatticeKit

// One writer per account. Coalesce text and reply changes before saving and
// serialize writes so an old keystroke cannot undo a later send or clear.
final class DraftStorage {
    var loaded = Set<String>()
    var loading = Set<String>()
    var restoring = false
    var changed = Set<String>()
    var writer: Task<Void, Never>?
}

extension Chat {
    var hasPendingDrafts: Bool { draftStorage.writer != nil }

    func flushDrafts() async {
        await draftStorage.writer?.value
    }

    func trackDrafts<T: Equatable>(_ old: [String: T], _ new: [String: T]) {
        let store = draftStorage
        guard let account, !store.restoring, !preview else { return }
        for key in old.keys where new[key] == nil { store.changed.insert(key) }
        for (key, value) in new where old[key] != value { store.changed.insert(key) }
        store.loaded.formUnion(store.changed)
        guard !store.changed.isEmpty, store.writer == nil else { return }
        store.writer = Task { [weak self] in
            defer { store.writer = nil }
            try? await Task.sleep(for: .milliseconds(150))
            while let self, self.account === account, let key = store.changed.popFirst() {
                let (room, thread) = Self.timelineLocation(key)
                let value = MessageDraft(self.drafts[key] ?? "", replyingTo: self.replies[key]?.eventID)
                do {
                    try await account.saveDraft(value, in: room, thread: thread)
                } catch {
                    if self.account === account { self.notice = "Couldn’t save a draft on this Mac." }
                }
            }
        }
    }

    func restoreDraft(for room: String) {
        guard let account, !preview else { return }
        let key = draftKey(room)
        let store = draftStorage
        guard !store.loaded.contains(key), store.loading.insert(key).inserted else { return }
        let thread = threadRoot
        Task { [weak self] in
            defer { store.loading.remove(key) }
            do {
                let draft = try await account.draft(in: room, thread: thread)
                guard let self, self.account === account,
                      store.loaded.insert(key).inserted, let draft else { return }
                store.restoring = true
                defer { store.restoring = false }
                self.drafts[key] = draft.text
                if let event = draft.replyingTo {
                    self.replies[key] = Quote(event, "", "an earlier message", "")
                    if self.selected == room && self.threadRoot == thread {
                        self.refreshDraftReply(for: room)
                    }
                }
            } catch {
                if self?.account === account { self?.notice = "Couldn’t load the saved draft." }
            }
        }
    }

    // Store only the event ID. The sender and excerpt come from the current
    // timeline, including any edits or redactions since the previous launch.
    func refreshDraftReply(for room: String) {
        let key = draftKey(room)
        guard let quote = replies[key], quote.sender.isEmpty,
              let original = posts.first(where: { $0.eventID == quote.eventID })?.reference else { return }
        let restoring = draftStorage.restoring
        draftStorage.restoring = true
        replies[key] = original
        draftStorage.restoring = restoring
    }

    func retrySend(_ post: Post) { resolveSend(post, discard: false) }
    func discardSend(_ post: Post) { resolveSend(post, discard: true) }

    private func resolveSend(_ post: Post, discard: Bool) {
        guard let transaction = post.failedTransactionID, let selected, let active, let account,
              let current = posts.first(where: { $0.failedTransactionID == transaction && $0.sender == user }),
              let recoverable = current.failureIsRecoverable,
              pendingSendActions.insert(transaction).inserted else { return }
        Task {
            defer { pendingSendActions.remove(transaction) }
            do {
                // A recoverable failure pauses the entire room queue. A parked
                // failure instead needs the SDK to retry that same transaction.
                let changed: Bool
                if discard {
                    changed = try await active.discardSend(transaction: transaction)
                } else if recoverable {
                    changed = true
                } else {
                    changed = try await active.retrySend(transaction: transaction)
                }
                if changed && recoverable { try account.setSendingEnabled(true, in: selected) }
                if !changed, self.active === active { notice = "This message is no longer pending." }
            } catch {
                guard self.active === active else { return }
                notice = discard ? "Couldn’t discard this message." : "Couldn’t retry this message."
            }
        }
    }
}
