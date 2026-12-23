import Foundation
import MatrixRustSDK

// Drafts contain full Matrix IDs so that two people with the same display
// name stay distinct, even if a draft is restored before members are loaded.
package enum Mention {
    package struct Query: Equatable, Sendable {
        package let range: NSRange
        package let filter: String
    }

    package static func query(in text: String, selection: NSRange) -> Query? {
        let value = text as NSString
        let end = selection.location
        guard selection.length == 0, end > 0, end <= value.length else { return nil }
        let start = max(0, end - 255)
        let marker = value.range(of: "@", options: .backwards, range: NSRange(location: start, length: end - start))
        guard marker.location != NSNotFound else { return nil }
        if marker.location > 0 {
            let prefix = value.substring(with: NSRange(location: marker.location - 1, length: 1))
            guard prefix.rangeOfCharacter(from: .whitespacesAndNewlines) != nil else { return nil }
        }
        let range = NSRange(location: marker.location, length: end - marker.location)
        let filter = String(value.substring(with: range).dropFirst())
        guard !filter.contains(where: { $0.isWhitespace || $0 == ":" }) else { return nil }
        return Query(range: range, filter: filter)
    }

    package static func ids(in text: String) -> [String] {
        guard text.contains("@") else { return [] }
        var users = [String]()
        var seen = Set<String>()
        for (i, part) in text.split(separator: "`", omittingEmptySubsequences: false).enumerated() where i.isMultiple(of: 2) {
            for word in part.split(whereSeparator: \.isWhitespace) where word.first == "@" {
                var token = word
                while let last = token.last, ".,;:!?".contains(last) { token.removeLast() }
                guard token.contains(":"), token.utf8.count <= 255,
                      let encoded = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                      case .user(let user)? = parseMatrixEntityFrom(uri: "https://matrix.to/#/\(encoded)")?.id,
                      user == token, seen.insert(user).inserted else { continue }
                users.append(user)
            }
        }
        return users
    }
}
