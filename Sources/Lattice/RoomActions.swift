import LatticeKit
import SwiftUI

extension Chat {
    func openWhenJoined(_ id: String) {
        pendingRoom = id
        if spaces.contains(where: { $0.id == id }) {
            pendingRoom = nil
            chooseSpace(id)
            return
        }
        guard rooms.contains(where: { $0.id == id }) else { return }
        pendingRoom = nil
        filter = ""
        select(id)
    }

    func toggleFavourite(_ id: String) {
        let value = !pinned.contains(id)
        if preview {
            if value { pinned.insert(id) } else { pinned.remove(id) }
            if scope == .favourites { ensureSelection() }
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
