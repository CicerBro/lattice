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
    guard !chat.switchingRooms, chat.selected == "mira-direct", chat.spaceID == nil,
          chat.roomTabs.map(\.id) == ["mira-direct"] else {
        print("FAIL ⌘K direct message selection")
        exit(96)
    }
    chat.chooseSpace("studio")
    chat.select("general")
    try? await Task.sleep(for: .milliseconds(250))
    print("PASS ⌘K opens from the composer, takes focus and jumps across Spaces")
}

func checkRoomTabs(_ chat: Chat, window: NSWindow, editor: NSTextView) async {
    chat.select("mira-direct")
    chat.select("design")
    guard chat.roomTabs.map(\.id) == ["design"] else {
        print("FAIL normal DM and channel navigation should reuse the active tab")
        exit(123)
    }
    chat.chooseSpace("studio")
    chat.select("general")
    chat.select("design", inNewTab: true)
    chat.select("development", inNewTab: true)
    let extra = ["announcements", "feedback", "photography", "music", "weekend", "mira-direct"]
    for id in extra { chat.select(id, inNewTab: true) }
    guard chat.roomTabs.map(\.id) == ["general", "design", "development"] + extra,
          chat.selected == extra.last else {
        print("FAIL opening more tabs evicted an existing room")
        exit(125)
    }
    let original = chat.tabIDs
    chat.moveTab("mira-direct", to: "general")
    guard chat.tabIDs == ["mira-direct"] + original.dropLast(), chat.selected == "mira-direct" else { exit(128) }
    chat.moveTab("mira-direct", to: "weekend")
    chat.moveTab("general", to: "design")
    guard chat.tabIDs == ["design", "general"] + original.dropFirst(2), chat.selected == "mira-direct" else { exit(129) }
    chat.moveTab("design", to: "design")
    chat.moveTab("general", to: "missing")
    chat.moveTab("missing", to: "general")
    chat.moveTab("general", to: "design")
    guard chat.tabIDs == original else { exit(130) }
    print("PASS reordering active and background tabs preserves the selected room")
    chat.select("design")
    for id in extra { chat.closeTab(id) }
    guard chat.selected == "design" else { exit(126) }
    print("PASS opening nine tabs preserves every room in order")
    chat.select("feedback")
    guard chat.roomTabs.map(\.id) == ["general", "feedback", "development"] else { exit(124) }
    chat.select("design")
    chat.drafts["design"] = "Unsent"
    chat.select("development", inNewTab: true)
    guard chat.closeTab("design"), chat.selected == "development",
          chat.roomTabs.map(\.id) == ["general", "development"] else { exit(120) }
    chat.select("design", inNewTab: true)
    guard chat.drafts["design"] == "Unsent", chat.closeTab("development"),
          chat.roomTabs.map(\.id) == ["general", "design"] else { exit(121) }
    chat.drafts["design"] = nil
    chat.select("development", inNewTab: true)
    chat.select("design")
    try? await Task.sleep(for: .milliseconds(200))
    for (flags, expected) in [(NSEvent.ModifierFlags.control, ["general", "development"]), (.command, ["general"])] {
        window.makeFirstResponder(editor)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: flags == .control ? "\u{17}" : "w",
            charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
        NSApp.sendEvent(key)
        try? await Task.sleep(for: .milliseconds(200))
        guard window.isVisible, chat.selected == expected.last, chat.roomTabs.map(\.id) == expected else {
            print("FAIL closing a room tab from the composer", flags)
            exit(119)
        }
    }
    guard !chat.closeTab("general"), chat.selected == "general" else { exit(122) }
    print("PASS normal navigation reuses the active tab and explicit opens avoid duplicates")
    print("PASS closing background tabs preserves drafts and ⌃W and ⌘W close only the active tab")
}
