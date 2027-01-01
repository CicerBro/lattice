import Foundation

/// One SDK index, including events that have receipts but no visible row.
package struct TimelineSlot: Sendable {
    let post: Post?
    let receipts: [MessageReader]

    package init(_ post: Post?, receipts: [MessageReader] = []) {
        self.post = post
        self.receipts = receipts
    }
}

package extension Array where Element == TimelineSlot {
    /// Resolve positions after applying the entire diff. Keep the original slots
    /// intact so pagination and edits can change the nearest eligible message.
    var visiblePosts: [Post] {
        var rows = compactMap(\.post)
        var row = rows.endIndex
        var seen = Set<String>()
        var pending = Set<String>()
        for slot in reversed() {
            if slot.post != nil { row -= 1 }
            guard !slot.receipts.isEmpty || !pending.isEmpty else { continue }
            guard let post = slot.post, post.receiptID != nil else {
                for reader in slot.receipts where seen.insert(reader.id).inserted {
                    pending.insert(reader.id)
                }
                continue
            }

            // A position on a hidden event or the reader's own reply covers
            // earlier messages, but its timestamp belongs to that later event.
            for id in pending where id != post.sender {
                rows[row].readers.append(MessageReader(id, date: nil))
                pending.remove(id)
            }
            for reader in slot.receipts where seen.insert(reader.id).inserted {
                if reader.id == post.sender {
                    pending.insert(reader.id)
                } else {
                    rows[row].readers.append(reader)
                }
            }
            rows[row].readers.sort {
                if $0.date == $1.date { return $0.id < $1.id }
                return ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
            }
        }
        return rows
    }
}
