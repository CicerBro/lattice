import Foundation

package struct SidebarFolder: Codable, Equatable, Identifiable, Sendable {
    package let id: UUID
    package let scope: String
    package var title = "Folder"
    package var expanded = true
    package var items: [String]
}

package struct SidebarGroup<Item: Identifiable>: Identifiable where Item.ID == String {
    package let folder: SidebarFolder?
    package let items: [Item]
    package var id: String { folder?.id.uuidString ?? items[0].id }
}

package enum SidebarPlacement: Sendable { case before, onto, after }

// Matrix room IDs and local folder UUIDs share a section's top-level order.
// Folder members already have their own order in SidebarFolder.items.
package struct SidebarFolders: Codable, Equatable, Sendable {
    package private(set) var folders = [SidebarFolder]()
    // Optional for layouts saved before reordering was introduced.
    private var orders: [String: [String]]?
    package init() {}

    package func groups<Item: Identifiable>(_ items: [Item], in scope: String) -> [SidebarGroup<Item>]
        where Item.ID == String {
        let local = folders.filter { $0.scope == scope }
        guard !local.isEmpty || orders?[scope] != nil else { return items.map { SidebarGroup(folder: nil, items: [$0]) } }
        let visible = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var membership = [String: SidebarFolder]()
        for folder in local {
            for id in folder.items { membership[id] = folder }
        }
        var shown = Set<UUID>()
        let groups: [SidebarGroup<Item>] = items.compactMap { item in
            guard let folder = membership[item.id] else { return SidebarGroup(folder: nil, items: [item]) }
            guard shown.insert(folder.id).inserted else { return nil }
            return SidebarGroup(folder: folder, items: folder.items.compactMap { visible[$0] })
        }
        guard let saved = orders?[scope] else { return groups }
        var pending = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = saved.compactMap { pending.removeValue(forKey: $0) }
        return ordered + groups.filter { pending[$0.id] != nil }
    }

    package mutating func drop(_ source: String, _ placement: SidebarPlacement, _ target: String,
                               in scope: String, visible: [String]) {
        guard source != target else { return }
        let local = folders.filter { $0.scope == scope }
        let origin = local.first { $0.items.contains(source) }
        let parent = local.first { $0.items.contains(target) }
        let header = local.first { $0.id.uuidString == target }
        let movingFolder = local.contains { $0.id.uuidString == source }
        guard visible.contains(origin?.id.uuidString ?? source),
              visible.contains(parent?.id.uuidString ?? target) else { return }

        // Reorder children directly, including when moving into a different folder.
        if let parent, !movingFolder, placement != .onto {
            if origin?.id != parent.id {
                detach(source, in: scope)
                orders?[scope]?.removeAll { $0 == source }
            }
            guard let index = folders.firstIndex(where: { $0.id == parent.id }) else { return }
            folders[index].items.place(source, placement, target)
            return
        }

        let anchor = parent?.id.uuidString ?? target
        guard source != anchor else { return }
        if placement == .onto {
            guard !movingFolder, origin == nil || origin?.id != (parent ?? header)?.id else { return }
        }

        // Only snapshot ordering on a drop. Sync may have supplied just part of the list.
        var order = orders?[scope] ?? []
        let known = Set(order)
        order.append(contentsOf: visible.filter { !known.contains($0) })
        if orders == nil { orders = [:] }
        orders?[scope] = order
        if let origin {
            detach(source, in: scope)
            // Dropping next to one's own two-item folder leaves one ungrouped sibling.
            if origin.id.uuidString == anchor, origin.items.count == 2,
               let sibling = origin.items.first(where: { $0 != source }) {
                orders?[scope]?.place(source, placement, sibling)
                return
            }
        }
        if placement != .onto {
            orders?[scope]?.place(source, placement, anchor)
        } else {
            orders?[scope]?.removeAll { $0 == source }
            if let destination = parent ?? header,
               let index = folders.firstIndex(where: { $0.id == destination.id }) {
                folders[index].items.append(source)
            } else {
                let folder = SidebarFolder(id: UUID(), scope: scope, items: [target, source])
                folders.append(folder)
                replace(target, with: [folder.id.uuidString], in: scope)
            }
        }
    }

    private mutating func replace(_ key: String, with ids: [String], in scope: String) {
        guard let index = orders?[scope]?.firstIndex(of: key) else { return }
        orders?[scope]?.replaceSubrange(index...index, with: ids)
    }

    private mutating func detach(_ item: String, in scope: String) {
        guard let index = folders.firstIndex(where: { $0.scope == scope && $0.items.contains(item) }) else { return }
        folders[index].items.removeAll { $0 == item }
        if folders[index].items.count < 2 { dissolve(folders[index].id) }
    }

    package mutating func remove(_ item: String, in scope: String) {
        guard let folder = folders.first(where: { $0.scope == scope && $0.items.contains(item) }) else { return }
        if folder.items.count == 2 { dissolve(folder.id); return }
        detach(item, in: scope)
        orders?[scope]?.place(item, .after, folder.id.uuidString)
    }

    package mutating func dissolve(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        let folder = folders.remove(at: index)
        replace(id.uuidString, with: folder.items, in: folder.scope)
    }

    package mutating func toggle(_ id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].expanded.toggle()
    }

    package mutating func rename(_ id: UUID, to value: String) {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].title = String(name.prefix(64))
    }

    package static func load(from url: URL) throws -> Self {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    package func save(to url: URL) throws {
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

private extension Array where Element == String {
    mutating func place(_ source: String, _ placement: SidebarPlacement, _ target: String) {
        guard source != target, contains(target) else { return }
        removeAll { $0 == source }
        if let index = firstIndex(of: target) {
            insert(source, at: placement == .before ? index : index + 1)
        }
    }
}

package extension Account {
    var sidebarFile: URL { path.appending(path: "sidebar.json") }
}
