import SwiftUI
import UniformTypeIdentifiers
import LatticeKit

// The payload is local to this process. Never put Matrix room IDs on the text pasteboard.
private nonisolated struct SidebarDrag: Codable, Transferable {
    let session: UUID
    let scope: String
    let item: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.matrixmacos.lattice.sidebar-item"))
            .visibility(.ownProcess)
    }
}

private struct FolderTarget: ViewModifier {
    let chat: Chat
    let scope, target: String
    @ViewState private var hovering = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if hovering { RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.accent, lineWidth: 2).allowsHitTesting(false) }
            }
            .dropDestination(for: SidebarDrag.self, isEnabled: true) { items, _ in
                guard let drag = items.first, drag.session == chat.sidebarSession, drag.scope == scope else { return }
                chat.folders.move(drag.item, onto: target, in: scope)
            }
            .onDropSessionUpdated { session in
                hovering = session.phase == .entering || session.phase == .active
            }
    }
}

private struct FolderMenu: ViewModifier {
    let chat: Chat
    let folder: SidebarFolder
    @ViewState private var renaming = false
    @ViewState private var title = ""

    func body(content: Content) -> some View {
        content.contextMenu {
            Button("Rename Folder…") { title = folder.title; renaming = true }
            Button("Ungroup Folder") { chat.folders.dissolve(folder.id) }
        }
        .alert("Rename Folder", isPresented: $renaming) {
            TextField("Folder name", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Save") { chat.folders.rename(folder.id, to: title) }
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

extension View {
    func folderHeader(_ chat: Chat, folder: SidebarFolder, target: String) -> some View {
        modifier(FolderTarget(chat: chat, scope: folder.scope, target: target))
            .modifier(FolderMenu(chat: chat, folder: folder))
    }

    @ViewBuilder func folderItem(_ chat: Chat, scope: String, item: String, grouped: Bool) -> some View {
        let draggable = self.draggable(SidebarDrag(session: chat.sidebarSession, scope: scope, item: item))
            .modifier(FolderTarget(chat: chat, scope: scope, target: item))
        if grouped {
            draggable.contextMenu {
                Button("Remove from Folder") { chat.folders.remove(item, in: scope) }
            }
        } else {
            draggable
        }
    }
}
