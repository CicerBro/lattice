import Foundation

package struct Channel: Identifiable, Equatable, Sendable {
    package let id: String
    package var title, topic: String
    package var unread: UInt64 = 0
    package var unreadNotifications: UInt64 = 0
    package var mentions: UInt64 = 0
    package var alerts: RoomAlerts = .inherit
    package var invited = false
    package var isSpace = false
    package var isVoice = false
    package var isDirect = false
    package var inviter: String?
    package var canRename = false
    package var canSetTopic = false
    package var canInvite = false
    package var favourite = false
    package var markedUnread = false
    package var hasUnread: Bool { markedUnread || unread > 0 || unreadNotifications > 0 || mentions > 0 }
    package var avatar: String?
    package init(_ id: String, _ title: String, _ topic: String = "", avatar: String? = nil) {
        self.avatar = avatar
        self.id = id
        self.title = title
        self.topic = topic
    }
}

package struct Quote: Equatable, Sendable {
    package let eventID, sender, name, excerpt: String
    package var avatar: String?
    package init(_ id: String, _ sender: String, _ name: String, _ body: String, avatar: String? = nil) {
        self.avatar = avatar
        self.eventID = id
        self.sender = sender
        self.name = name
        excerpt = body.prefix(240).split(whereSeparator: { $0.isNewline }).joined(separator: " ")
    }
}

package struct EmojiCount: Equatable, Sendable {
    package let key: String
    package var senders: [String: Date]
    private let user: String
    package var count: Int { senders.count }
    package var mine: Bool { senders[user] != nil }

    package init(_ key: String, senders: [String: Date], user: String) {
        self.key = key
        self.senders = senders
        self.user = user
    }
}

package struct MessageReader: Identifiable, Equatable, Sendable {
    package let id: String
    package let date: Date?

    package init(_ id: String, date: Date?) {
        self.id = id
        self.date = date
    }
}

package struct Post: Identifiable, Equatable, Sendable {
    package let id, sender, name: String
    // Keep the source for edits. Only the local preview edits posts in place.
    package var text: String { didSet { formatting = MessageFormatting.preview(text) } }
    package var formatting: MessageFormatting?
    package let date: Date
    package let status: String?
    package var pendingTransactionID: String?
    package var failureIsRecoverable: Bool?
    package var failedTransactionID: String? { failureIsRecoverable == nil ? nil : pendingTransactionID }
    package let eventID: String?
    package var avatar: String?
    package var quote: Quote?
    package var threadRoot: String?
    package var threadCount = 0
    package var attachment: Attachment?
    package var reactions = [EmojiCount]()
    package var mentions: [String] = []
    package var editable = false
    package var edited = false
    package var readMarker = false
    package var receiptID: String?
    package var readers = [MessageReader]()
    package var missingSession: String?
    package var needsKeys: Bool { missingSession != nil }
    package var reference: Quote? { eventID.map { Quote($0, sender, name, formatting?.string ?? text, avatar: avatar) } }
    package init(_ id: String, _ sender: String, _ name: String, _ text: String,
                 _ date: Date, status: String? = nil, eventID: String? = nil, quote: Quote? = nil,
                 previewMarkdown: Bool = true) {
        self.eventID = eventID
        self.quote = quote
        self.id = id
        self.sender = sender
        self.name = name
        self.text = text
        self.formatting = previewMarkdown ? MessageFormatting.preview(text) : nil
        self.date = date
        self.status = status
    }
}

package enum Edit<Value: Sendable>: Sendable {
    case replace([Value]), append([Value]), insert(Int, Value), set(Int, Value)
    case remove(Int), trim(Int), pop
}

package extension Array where Element: Sendable {
    mutating func apply(_ edits: [Edit<Element>]) {
        for edit in edits {
            switch edit {
            case .replace(let values): self = values
            case .append(let values): append(contentsOf: values)
            case let .insert(i, value): insert(value, at: i)
            case let .set(i, value): self[i] = value
            case .remove(let i): remove(at: i)
            case .trim(let n): if n < count { removeLast(count - n) }
            case .pop: _ = popLast()
            }
        }
    }
}

package enum Problem: Error { case invalidServer, noRoom, noSecrets, keychain }

package func serverURL(_ input: String) throws -> String {
    let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let address = value.contains("://") ? value : "https://" + value
    guard let parts = URLComponents(string: address), let host = parts.host, !host.isEmpty,
          parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
          parts.scheme == "https" || (parts.scheme == "http" && ["127.0.0.1", "localhost"].contains(host))
    else { throw Problem.invalidServer }
    return address
}
