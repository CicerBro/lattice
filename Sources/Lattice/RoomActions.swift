import LatticeKit
import SwiftUI

extension Chat {
    func toggleFavourite(_ id: String) {
        let value = !pinned.contains(id)
        if preview {
            if value { pinned.insert(id) } else { pinned.remove(id) }
        } else if let account {
            Task {
                do { try await account.setFavourite(id, value: value) }
                catch {
                    if self.account === account { notice = "Couldn’t update your favourites." }
                }
            }
        }
    }
}
