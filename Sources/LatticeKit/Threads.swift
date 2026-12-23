import MatrixRustSDK

package struct ThreadPreview: Identifiable, Sendable {
    package let id: String
    package let name: String
    package let avatar: String?
    package let excerpt: String
    package let count: Int

    package init(_ post: Post) {
        id = post.eventID ?? post.id
        name = post.name
        avatar = post.avatar
        excerpt = post.reference?.excerpt ?? post.text
        count = post.threadCount
    }

    fileprivate init(_ thread: ThreadListItem) {
        let root = thread.rootEvent
        id = root.eventId
        count = Int(thread.numReplies)
        if case .ready(let display, let ambiguous, let url, _, _) = root.senderProfile {
            name = ambiguous ? root.sender : display ?? root.sender
            avatar = url
        } else {
            name = root.sender
            avatar = nil
        }
        if case .msgLike(let value) = root.content, case .message(let message) = value.kind {
            excerpt = String(message.body.prefix(240))
        } else {
            excerpt = "Open thread to view messages"
        }
    }
}

/// Scoped to the open popover. Paging here leaves the current timeline untouched.
package final class ThreadDirectory: Sendable {
    private let service: ThreadListService

    package init(_ account: Account, room id: String) throws {
        guard let room = try account.client.getRoom(roomId: id) else { throw Problem.noRoom }
        service = room.threadListService()
    }

    package func loadMore() async throws -> (items: [ThreadPreview], end: Bool) {
        try await service.paginate()
        return (service.items().map(ThreadPreview.init), service.paginationState() == .idle(endReached: true))
    }
}
