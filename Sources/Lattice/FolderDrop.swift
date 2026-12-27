import SwiftUI
import UniformTypeIdentifiers
import LatticeKit

// The payload is local to this process. Never put Matrix room IDs on the text pasteboard.
private nonisolated struct SidebarDrag: Codable, Hashable, Transferable {
    let session: UUID
    let scope: String
    let item: String
    let folder: Bool

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.matrixmacos.lattice.sidebar-item"))
            .visibility(.ownProcess)
    }
}

private struct SidebarOrderKey: EnvironmentKey {
    static let defaultValue = [String]()
}

extension EnvironmentValues {
    var sidebarOrder: [String] {
        get { self[SidebarOrderKey.self] }
        set { self[SidebarOrderKey.self] = newValue }
    }
}

private struct FolderTarget: ViewModifier {
    let chat: Chat
    let scope, target: String
    var folder = false
    @Environment(\.sidebarOrder) private var order
    @ViewState private var hovering: SidebarPlacement?

    private func placement(_ session: DropSession, source: SidebarDrag?) -> SidebarPlacement? {
        if let source {
            guard source.scope == scope, source.session == chat.sidebarSession, source.item != target else { return nil }
        }
        let fraction = session.location.y / max(1, session.size.height)
        if source?.folder == true { return fraction < 0.5 ? .before : .after }
        if fraction < 0.28 { return .before }
        if fraction > 0.72 { return .after }
        return .onto
    }

    func body(content: Content) -> some View {
        let drag = SidebarDrag(session: chat.sidebarSession, scope: scope, item: target, folder: folder)
        let inset: CGFloat = scope == "spaces" ? 4 : 1
        content
            .draggable(SidebarDrag.self, id: \.self, item: drag)
            .overlay {
                if hovering == .onto {
                    RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.accent, lineWidth: 2).allowsHitTesting(false)
                }
            }
            .padding(.vertical, inset)
            .contentShape(Rectangle())
            .overlay(alignment: hovering == .before ? .top : .bottom) {
                if hovering == .before || hovering == .after {
                    Capsule().fill(Ink.accent).frame(height: 2).allowsHitTesting(false)
                }
            }
            .dropDestination(for: SidebarDrag.self, isEnabled: true) { items, session in
                guard let source = items.first, let position = placement(session, source: source) else { return }
                chat.folders.drop(source.item, position, target, in: scope, visible: order)
            }
            .onDropSessionUpdated { session in
                let source = session.localSession?.draggedItemIDs(for: SidebarDrag.self).first
                hovering = session.phase == .entering || session.phase == .active
                    ? placement(session, source: source) : nil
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
    func folderHeader(_ chat: Chat, folder: SidebarFolder) -> some View {
        modifier(FolderTarget(chat: chat, scope: folder.scope, target: folder.id.uuidString, folder: true))
            .modifier(FolderMenu(chat: chat, folder: folder))
    }

    func folderItem(_ chat: Chat, scope: String, item: String, grouped: Bool) -> some View {
        modifier(FolderTarget(chat: chat, scope: scope, target: item))
            .contextMenu {
                SidebarMenu(chat: chat, target: scope == "spaces" ? .space(item) : .room(item))
                if grouped {
                    Divider()
                    Button("Remove from Folder") { chat.folders.remove(item, in: scope) }
                }
            }
    }
}
