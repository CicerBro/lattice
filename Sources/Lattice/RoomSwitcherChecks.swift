import AppKit

func checkRoomSwitcher(_ chat: Chat, window: NSWindow, editor: NSTextView) async {
    window.makeFirstResponder(editor)
    guard window.firstResponder === editor, let key = NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "k", charactersIgnoringModifiers: "k", isARepeat: false, keyCode: 40),
        NSApp.mainMenu?.performKeyEquivalent(with: key) == true else { print("FAIL ⌘K command"); exit(94) }
    try? await Task.sleep(for: .milliseconds(500))
    guard chat.switchingRooms, let sheet = window.attachedSheet,
          let field = sheet.firstResponder as? NSTextView, field.isFieldEditor else {
        print("FAIL ⌘K did not focus room query")
        exit(95)
    }
    if let dir = ProcessInfo.processInfo.environment["APP_SNAPSHOT"], let content = sheet.contentView {
        capture(content, at: dir + "/switcher.png")
    }
    field.insertText("mira", replacementRange: field.selectedRange())
    try? await Task.sleep(for: .milliseconds(120))
    field.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    try? await Task.sleep(for: .milliseconds(500))
    guard !chat.switchingRooms, chat.selected == "mira-direct", chat.spaceID == nil else {
        print("FAIL ⌘K direct message selection")
        exit(96)
    }
    chat.chooseSpace("studio")
    chat.select("general")
    try? await Task.sleep(for: .milliseconds(250))
    print("PASS ⌘K opens from the composer, takes focus and jumps across Spaces")
}
