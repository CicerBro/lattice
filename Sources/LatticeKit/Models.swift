import Foundation

package struct Channel: Identifiable, Equatable, Sendable {
    package let id, title, topic: String
    package init(_ id: String, _ title: String, _ topic: String = "") {
        self.id = id
        self.title = title
        self.topic = topic
    }
}

package struct Post: Identifiable, Equatable, Sendable {
    package let id, sender, name, text: String
    package let date: Date
    package let status: String?
    package init(_ id: String, _ sender: String, _ name: String, _ text: String,
                 _ date: Date, status: String? = nil) {
        self.id = id
        self.sender = sender
        self.name = name
        self.text = text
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
