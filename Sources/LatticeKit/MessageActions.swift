import MatrixRustSDK

package extension Conversation {
    internal func messageContent(_ text: String, mentioning users: [String]) -> RoomMessageEventContentWithoutRelation {
        let content = messageEventContentFromMarkdown(md: text)
        return users.isEmpty ? content : content.withMentions(mentions: Mentions(userIds: users, room: false))
    }

    func editMessage(_ event: String, text: String) async throws {
        let content = messageContent(text, mentioning: Mention.ids(in: text))
        try await timeline.edit(eventOrTransactionId: .eventId(eventId: event), newContent: .roomMessage(content: content))
    }

    func removeMessage(_ event: String) async throws {
        try await timeline.redactEvent(eventOrTransactionId: .eventId(eventId: event), reason: nil)
    }
}
