import Foundation
import LatticeKit

func checkFolders() throws {
    let list = ["a", "b", "c", "d", "e"].map { Channel($0, $0) }
    var sidebar = SidebarFolders()
    let scope = "channels/studio"
    func move(_ source: String, _ placement: SidebarPlacement, _ target: String, in section: String) {
        let visible = sidebar.groups(list, in: section).map(\.id)
        sidebar.drop(source, placement, target, in: section, visible: visible)
    }
    move("a", .onto, "a", in: scope)
    require(sidebar.folders.isEmpty, "ignore self drops")
    move("b", .onto, "a", in: scope)
    move("c", .onto, "b", in: scope)
    move("b", .onto, "c", in: scope)
    move("a", .onto, "b", in: "spaces")
    let id = sidebar.folders[0].id
    sidebar.rename(id, to: " Work ")
    sidebar.toggle(id)
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try sidebar.save(to: url)
    let saved = try SidebarFolders.load(from: url)
    let first = saved.groups(list, in: scope)[0]
    require(saved == sidebar && first.folder?.expanded == false && first.folder?.title == "Work"
        && first.items.map(\.id) == ["a", "b", "c"], "folder membership, name and disclosure survive restart")
    require(saved.groups([list[1]], in: scope)[0].items.count == 1
        && saved.groups(list, in: "channels/other").count == 5, "partial sync and independent Space layouts")
    move("e", .onto, "d", in: scope)
    move("b", .onto, "e", in: scope)
    require(sidebar.groups(list, in: scope).map { $0.items.map(\.id) } == [["a", "c"], ["d", "e", "b"]],
            "move items between folders without duplicates")
    sidebar.remove("a", in: scope)
    require(!sidebar.folders.contains { $0.id == id }, "automatically ungroup the last item")
    sidebar.dissolve(sidebar.folders.last!.id)
    require(sidebar.groups(list, in: scope).count == 5 && sidebar.groups(list, in: "spaces").count == 4,
            "ungroup only the selected folder and preserve all rooms")

    move("e", .before, "a", in: scope)
    move("b", .after, "c", in: scope)
    require(sidebar.groups(list, in: scope).map(\.id) == ["e", "a", "c", "b", "d"], "move rooms before and after rows")
    move("c", .onto, "b", in: scope)
    let folder = sidebar.folders.last!.id
    move(folder.uuidString, .before, "e", in: scope)
    move("c", .before, "b", in: scope)
    move("d", .after, "c", in: scope)
    let expected = [["c", "d", "b"], ["e"], ["a"]]
    require(sidebar.groups(list, in: scope).map { $0.items.map(\.id) } == expected, "reorder a folder and its children")
    move("e", .before, sidebar.folders[0].id.uuidString, in: "spaces")
    move(sidebar.folders[0].id.uuidString, .after, "d", in: "spaces")
    try sidebar.save(to: url)
    let restored = try SidebarFolders.load(from: url)
    require(restored.groups(list.reversed(), in: scope).map { $0.items.map(\.id) } == expected
        && restored.groups(list, in: "spaces").map { $0.items.map(\.id) } == [["e"], ["c"], ["d"], ["b", "a"]],
        "restore independent room and Space orders after sync changes")
    sidebar.drop("a", .before, folder.uuidString, in: scope, visible: [folder.uuidString, "a"])
    sidebar.dissolve(folder)
    require(sidebar.groups(list + [Channel("f", "New")], in: scope).map(\.id) == ["a", "c", "d", "b", "e", "f"],
            "partial sync keeps hidden rows, ungroup in place and append new rooms")
    let legacy = try JSONDecoder().decode(SidebarFolders.self, from: Data(#"{"folders":[]}"#.utf8))
    require(legacy.groups(list, in: scope).map(\.id) == list.map(\.id), "load layouts saved before reordering")
}
