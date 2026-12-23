import MatrixRustSDK

package extension Conversation {
    func editMessage(_ event: String, text: String) async throws {
        let content = messageEventContentFromMarkdown(md: text)
        try await timeline.edit(eventOrTransactionId: .eventId(eventId: event), newContent: .roomMessage(content: content))
    }

    func removeMessage(_ event: String) async throws {
        try await timeline.redactEvent(eventOrTransactionId: .eventId(eventId: event), reason: nil)
    }
}
