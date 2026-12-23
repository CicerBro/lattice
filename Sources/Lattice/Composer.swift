import SwiftUI
import LatticeKit

struct Composer: NSViewRepresentable {
    let chat: Chat
    let completion: ComposerCompletion
    let shareTyping: Bool
    let roomID: String
    let replyID: String?
    let file: URL?
    @Binding var text: String
    let placeholder: String
    let send: () -> Void

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.borderType = .noBorder
        let editor = Input(frame: .zero)
        editor.textContainer?.widthTracksTextView = true
        editor.autoresizingMask = .width
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.font = ChatType.body
        editor.textContainerInset = NSSize(width: 0, height: 16)
        editor.isRichText = false
        editor.drawsBackground = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.allowsUndo = true
        editor.registerForDraggedTypes(editor.registeredDraggedTypes + [.fileURL])
        scroll.documentView = editor
        completion.editor = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? Input else { return }
        // Keep one text system for the window. Undo and marked text belong
        // to the outgoing room and may never cross into the new one.
        if editor.owner?.roomID != roomID {
            editor.unmarkText()
            editor.breakUndoCoalescing()
            editor.localUndo.removeAllActions()
            editor.string = ""
        }
        if (replyID != nil && editor.owner?.replyID != replyID) || (file != nil && editor.owner?.file != file) {
            editor.window?.makeFirstResponder(editor)
        }
        editor.owner = self
        editor.setAccessibilityLabel(placeholder)
        if editor.string != text, !editor.hasMarkedText() {
            editor.string = text
            editor.scrollRangeToVisible(NSRange(location: editor.string.utf16.count, length: 0))
        }
        editor.needsDisplay = true
    }

    final class Input: NSTextView {
        var owner: Composer?
        let localUndo = UndoManager()
        override var undoManager: UndoManager? { localUndo }

        override func didChangeText() {
            super.didChangeText()
            guard let owner else { return }
            owner.text = string
            owner.chat.members.typing(owner.shareTyping && !string.isEmpty)
            owner.completion.update(hasMarkedText() ? nil : Mention.query(in: string, selection: selectedRange()))
            needsDisplay = true
        }

        override func paste(_ sender: Any?) {
            if !accept(.general) { super.paste(sender) }
        }

        // NSTextView normally disables Paste for image-only clipboard data
        // because the editor itself accepts plain text.
        private func canPasteAttachment(_ action: Selector?) -> Bool {
            action == #selector(paste(_:)) && isEditable &&
                NSPasteboard.general.availableType(from: [.fileURL] + ClipboardFiles.imageTypes) != nil
        }

        override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
            canPasteAttachment(menuItem.action) || super.validateMenuItem(menuItem)
        }

        override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
            canPasteAttachment(item.action) || super.validateUserInterfaceItem(item)
        }

        private func accept(_ pasteboard: NSPasteboard) -> Bool {
            guard let owner else { return false }
            return owner.chat.pasteAttachment(pasteboard, room: owner.roomID)
        }

        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
            if sender.draggingPasteboard.availableType(from: [.fileURL]) != nil { return .copy }
            return super.draggingEntered(sender)
        }

        override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
            if sender.draggingPasteboard.availableType(from: [.fileURL]) != nil { return .copy }
            return super.draggingUpdated(sender)
        }

        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            if sender.draggingPasteboard.availableType(from: [.fileURL]) != nil {
                return accept(sender.draggingPasteboard)
            }
            return super.performDragOperation(sender)
        }

        override func mouseDown(with event: NSEvent) {
            owner?.completion.update(nil)
            super.mouseDown(with: event)
        }

        override func keyDown(with event: NSEvent) {
            if !hasMarkedText(), owner?.completion.handle(event) == true { return }
            if [36, 76].contains(event.keyCode), !hasMarkedText() {
                if event.modifierFlags.contains(.shift) { insertNewline(nil) }
                else { owner?.send() }
            } else { super.keyDown(with: event) }
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            if string.isEmpty, let owner {
                (owner.placeholder as NSString).draw(at: NSPoint(x: 5, y: 16), withAttributes: [
                    .foregroundColor: NSColor.placeholderTextColor, .font: ChatType.body
                ])
            }
        }
    }
}
