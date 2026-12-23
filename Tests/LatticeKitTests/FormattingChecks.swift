import Foundation
import LatticeKit

func checkFormatting() {
    let html = """
    <mx-reply><blockquote>hidden</blockquote></mx-reply><p><strong>Hello <em>there</em></strong><br><code>🌱</code></p>
    <p><del>old</del> <a href="https://matrix.org/?x=1&amp;y=2">Matrix</a></p>
    """
    let formatted = MessageFormatting.matrix("fallback", html: html)
    require(formatted?.string == "Hello there\n🌱\nold Matrix", "render Matrix blocks without reply fallback")
    require(formatted?.runs.contains { $0.style.contains([.stronglyEmphasized, .emphasized]) } == true &&
            formatted?.runs.contains { $0.style.contains(.code) } == true &&
            formatted?.runs.contains { $0.style.contains(.strikethrough) } == true, "nested Matrix text styles")
    require(formatted?.runs.last?.link?.absoluteString == "https://matrix.org/?x=1&y=2", "Matrix link URL")
    require(MessageFormatting.matrix("", html: "a<br />\nb")?.string == "a\nb", "one newline per hard break")
    require(MessageFormatting.matrix("literal **text**", html: nil) == nil, "plain Matrix bodies remain literal")
    let plain = MessageFormatting.matrix("👋 https://matrix.org/ and then https://example.org/", html: nil)
    require(plain?.runs.compactMap(\.link).count == 2, "plain web links with Unicode text")
    for href in ["file:///tmp/test", "javascript:alert(1)", "https://user@example.com", "custom://room"] {
        let value = MessageFormatting.matrix("fallback", html: "<a href=\"\(href)\">label</a>")
        require(value?.string == "label" && value?.runs.first?.link == nil, "strip unsafe URL")
    }
    require(MessageFormatting.matrix("fallback", html: "<strong>unclosed") == nil, "malformed XML uses text")
    require(MessageFormatting.matrix("fallback", html: "<!DOCTYPE a><p>other</p>") == nil, "ignore document declarations")
    let preview = Post("p", "user", "User", "**Hello** [Matrix](https://matrix.org/)", Date())
    require(preview.formatting?.runs.first?.style.contains(.stronglyEmphasized) == true &&
            preview.formatting?.string == "Hello Matrix", "preview inline Markdown")
}
