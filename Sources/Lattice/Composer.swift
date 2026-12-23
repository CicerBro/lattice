import SwiftUI

struct Composer: NSViewRepresentable {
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
        editor.font = .systemFont(ofSize: 16)
        editor.textContainerInset = NSSize(width: 0, height: 16)
        editor.isRichText = false
        editor.drawsBackground = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.allowsUndo = true
        scroll.documentView = editor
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
            owner?.text = string
            needsDisplay = true
        }

        override func keyDown(with event: NSEvent) {
            if [36, 76].contains(event.keyCode), !hasMarkedText() {
                if event.modifierFlags.contains(.shift) { insertNewline(nil) }
                else { owner?.send() }
            } else { super.keyDown(with: event) }
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            if string.isEmpty, let owner {
                (owner.placeholder as NSString).draw(at: NSPoint(x: 5, y: 16), withAttributes: [
                    .foregroundColor: NSColor.placeholderTextColor, .font: NSFont.systemFont(ofSize: 16)
                ])
            }
        }
    }
}
