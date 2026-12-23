import AppKit

func checkMentionCompletion(_ editor: Composer.Input, chat: Chat) async {
    guard chat.preview, editor.string.isEmpty, let completion = editor.owner?.completion else { exit(75) }
    let count = chat.posts.count
    editor.insertText("Hi @mir", replacementRange: NSRange(location: 0, length: 0))
    for _ in 0..<50 where completion.matches.isEmpty {
        try? await Task.sleep(for: .milliseconds(20))
    }
    guard completion.matches.map(\.id) == ["@mira:studio.local"],
          let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: editor.window?.windowNumber ?? 0, context: nil,
                                     characters: "\r", charactersIgnoringModifiers: "\r",
                                     isARepeat: false, keyCode: 36)
    else { print("FAIL member lookup in composer"); exit(76) }
    editor.keyDown(with: key)
    guard editor.string == "Hi @mira:studio.local ", chat.drafts["general"] == editor.string,
          completion.query == nil, chat.posts.count == count
    else { print("FAIL completion inserted or sent incorrectly"); exit(77) }
    editor.insertText("", replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    editor.localUndo.removeAllActions()
    print("PASS Return completes the selected mention without sending")
}
