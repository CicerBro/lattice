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

// Keep the server's ordering outside folders. A partial sync must never prune saved members.
package struct SidebarFolders: Codable, Equatable, Sendable {
    package private(set) var folders = [SidebarFolder]()
    package init() {}

    package func groups<Item: Identifiable>(_ items: [Item], in scope: String) -> [SidebarGroup<Item>]
        where Item.ID == String {
        let local = folders.filter { $0.scope == scope }
        guard !local.isEmpty else { return items.map { SidebarGroup(folder: nil, items: [$0]) } }
        let visible = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var membership = [String: SidebarFolder]()
        for folder in local {
            for id in folder.items { membership[id] = folder }
        }
        var shown = Set<UUID>()
        return items.compactMap { item in
            guard let folder = membership[item.id] else { return SidebarGroup(folder: nil, items: [item]) }
            guard shown.insert(folder.id).inserted else { return nil }
            return SidebarGroup(folder: folder, items: folder.items.compactMap { visible[$0] })
        }
    }

    package mutating func move(_ source: String, onto target: String, in scope: String) {
        guard source != target else { return }
        if folders.contains(where: { $0.scope == scope && $0.items.contains(source) && $0.items.contains(target) }) { return }
        remove(source, in: scope)
        if let index = folders.firstIndex(where: { $0.scope == scope && $0.items.contains(target) }) {
            folders[index].items.append(source)
        } else {
            folders.append(SidebarFolder(id: UUID(), scope: scope, items: [target, source]))
        }
    }

    package mutating func remove(_ item: String, in scope: String) {
        guard let index = folders.firstIndex(where: { $0.scope == scope && $0.items.contains(item) }) else { return }
        folders[index].items.removeAll { $0 == item }
        if folders[index].items.count < 2 { folders.remove(at: index) }
    }

    package mutating func dissolve(_ id: UUID) { folders.removeAll { $0.id == id } }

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

package extension Account {
    var sidebarFile: URL { path.appending(path: "sidebar.json") }
}
