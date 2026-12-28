import AppKit
import LatticeKit

/// The ellipsis and right-click share the same actions for a given event.
extension MessageCell {
    enum Action: Int {
        case reply, react, copy, jump, thread, edit, remove, retry, discard, view, save
    }

    override func menu(for event: NSEvent) -> NSMenu? { actionMenu() }

    func actionMenu() -> NSMenu? {
        guard let post, !post.readMarker else { return nil }
        let menu = NSMenu()
        func add(_ action: Action, _ title: String, _ symbol: String) {
            let item = menu.addItem(withTitle: title, action: #selector(choose), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.tag = action.rawValue
            item.target = self
            item.representedObject = post.id
        }
        if post.failedTransactionID != nil {
            add(.retry, "Retry sending", "arrow.clockwise")
            add(.discard, "Discard message…", "trash")
            menu.addItem(.separator())
        }
        if canReply {
            add(.reply, "Reply", "arrowshape.turn.up.left")
            add(.react, "Add reaction", "face.smiling")
            if !insideThread {
                add(.thread, post.threadCount > 0 || post.threadRoot != nil ? "Open thread" : "Start thread", "bubble.left.and.bubble.right")
            }
        }
        if post.quote != nil { add(.jump, "Jump to original", "arrow.up.backward") }
        add(.copy, "Copy message", "doc.on.doc")
        if let file = post.attachment {
            if file.isImage { add(.view, "View image", "photo") }
            add(.save, "Save attachment…", "arrow.down.circle")
        }
        if canChange {
            menu.addItem(.separator())
            if post.editable { add(.edit, "Edit message…", "pencil") }
            add(.remove, "Remove message…", "trash")
        }
        return menu
    }

    @objc func actions() {
        actionMenu()?.popUp(positioning: nil, at: NSPoint(x: 0, y: more.bounds.height), in: more)
    }

    @objc func choose(_ sender: NSMenuItem) {
        guard let action = Action(rawValue: sender.tag), sender.representedObject as? String == post?.id else { return }
        switch action {
        case .react: reactions.showMenu(more.isHidden ? self : more)
        case .discard: confirmDiscard()
        default: onAction?(action)
        }
    }

    @objc func confirmDiscard() {
        guard let window, let onAction else { return }
        let alert = NSAlert()
        alert.messageText = "Discard this unsent message?"
        alert.informativeText = "This removes it from the send queue."
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { onAction(.discard) }
        }
    }

    @objc func openOriginal() { onAction?(.jump) }
    @objc func openThread() { onAction?(.thread) }
    @objc func retry() { onAction?(.retry) }
}

class PointingButton: NSButton {
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(visibleRect, cursor: .pointingHand)
    }
}

final class MessageLink: PointingButton {
    init() {
        super.init(frame: .zero)
        isBordered = false
        alignment = .left
        lineBreakMode = .byTruncatingTail
    }

    required init?(coder: NSCoder) { nil }
}

/// Keep native text selection and links while exposing row actions over the message body.
final class MessageLabel: NSTextField {
    override func resetCursorRects() {
        super.resetCursorRects()
        guard allowsEditingTextAttributes, !visibleRect.isEmpty else { return }

        // Match the wrapping label's inset and rounded line height.
        let text = NSTextStorage(attributedString: attributedStringValue)
        let fullRange = NSRange(location: 0, length: text.length)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = ceil(ChatType.body.ascender - ChatType.body.descender)
        text.addAttribute(.paragraphStyle, value: style, range: fullRange)
        let storage = NSTextContentStorage()
        storage.textStorage = text
        let layout = NSTextLayoutManager()
        storage.addTextLayoutManager(layout)
        let container = NSTextContainer(size: bounds.size)
        container.lineFragmentPadding = 1
        layout.textContainer = container

        // Each segment covers only the linked text on one line, even when a URL wraps.
        text.enumerateAttribute(.link, in: fullRange) { link, range, _ in
            guard link != nil,
                  let start = storage.location(storage.documentRange.location, offsetBy: range.location),
                  let end = storage.location(start, offsetBy: range.length),
                  let linkRange = NSTextRange(location: start, end: end) else { return }
            layout.enumerateTextSegments(in: linkRange, type: .standard, options: .rangeNotRequired) { _, rect, _, _ in
                let visible = rect.intersection(self.visibleRect)
                if !visible.isEmpty { self.addCursorRect(visible, cursor: .pointingHand) }
                return true
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        if let editor = currentEditor(), editor.selectedRange.length > 0 { return super.menu(for: event) }
        return (superview as? MessageCell)?.actionMenu() ?? super.menu(for: event)
    }
}
