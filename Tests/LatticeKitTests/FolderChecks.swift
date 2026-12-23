import Foundation
import LatticeKit

func checkFolders() throws {
    let list = ["a", "b", "c", "d", "e"].map { Channel($0, $0) }
    var sidebar = SidebarFolders()
    let scope = "channels/studio"
    sidebar.move("a", onto: "a", in: scope)
    require(sidebar.folders.isEmpty, "ignore self drops")
    sidebar.move("b", onto: "a", in: scope)
    sidebar.move("c", onto: "b", in: scope)
    sidebar.move("b", onto: "c", in: scope)
    sidebar.move("a", onto: "b", in: "spaces")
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
    sidebar.move("e", onto: "d", in: scope)
    sidebar.move("b", onto: "e", in: scope)
    require(sidebar.groups(list, in: scope).map { $0.items.map(\.id) } == [["a", "c"], ["d", "e", "b"]],
            "move items between folders without duplicates")
    sidebar.remove("a", in: scope)
    require(!sidebar.folders.contains { $0.id == id }, "automatically ungroup the last item")
    sidebar.dissolve(sidebar.folders.last!.id)
    require(sidebar.groups(list, in: scope).count == 5 && sidebar.groups(list, in: "spaces").count == 4,
            "ungroup only the selected folder and preserve all rooms")
}
