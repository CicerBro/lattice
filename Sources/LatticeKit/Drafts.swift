import MatrixRustSDK

package struct MessageDraft: Equatable, Sendable {
    package let text: String
    package let replyingTo: String?

    package init(_ text: String, replyingTo: String? = nil) {
        self.text = text
        self.replyingTo = replyingTo
    }
}

package extension Account {
    // Use the same passphrase-protected local SDK store as the room state.
    func draft(in id: String, thread: String? = nil) async throws -> MessageDraft? {
        guard let draft = try await room(id).loadComposerDraft(threadRoot: thread) else { return nil }
        if case .reply(let event) = draft.draftType {
            return MessageDraft(draft.plainText, replyingTo: event)
        }
        return MessageDraft(draft.plainText)
    }

    func saveDraft(_ value: MessageDraft, in id: String, thread: String? = nil) async throws {
        let room = try room(id)
        if value.text.isEmpty && value.replyingTo == nil {
            try await room.clearComposerDraft(threadRoot: thread)
        } else {
            let kind = value.replyingTo.map { ComposerDraftType.reply(eventId: $0) } ?? .newMessage
            let draft = ComposerDraft(plainText: value.text, htmlText: nil, draftType: kind, attachments: [])
            try await room.saveComposerDraft(draft: draft, threadRoot: thread)
        }
    }

    func setSendingEnabled(_ enabled: Bool, in id: String) throws {
        try room(id).enableSendQueue(enable: enabled)
    }
}

package extension Conversation {
    func retrySend(transaction: String) async throws -> Bool {
        try await timeline.retrySend(itemId: .transactionId(transactionId: transaction), target: .event)
    }

    func discardSend(transaction: String) async throws -> Bool {
        try await timeline.abortSend(itemId: .transactionId(transactionId: transaction), target: .event)
    }
}
