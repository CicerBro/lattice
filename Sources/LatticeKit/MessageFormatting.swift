import Foundation
import MatrixRustSDK

extension MessageType {
    var formattedHTML: String? {
        let formatted: FormattedBody?
        switch self {
        case .text(let value): formatted = value.formatted
        case .notice(let value): formatted = value.formatted
        case .emote(let value): formatted = value.formatted
        case .audio(let value): formatted = value.formattedCaption
        case .video(let value): formatted = value.formattedCaption
        case .image(let value): formatted = value.formattedCaption
        case .file(let value): formatted = value.formattedCaption
        default: return nil
        }
        guard formatted?.format == .html else { return nil }
        return formatted?.body
    }
}

// Project into value types on the SDK callback. Ordinary messages keep only Post.text.
package struct MessageFormatting: Sendable, Equatable {
    package struct Run: Sendable, Equatable {
        package var text: String
        package var style: InlinePresentationIntent = []
        package var link: URL?
    }

    package let runs: [Run]
    package var string: String { runs.map(\.text).joined() }

    fileprivate static func webLink(_ url: URL?) -> URL? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }

    private static let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static func linked(_ run: Run) -> [Run] {
        guard run.link == nil, !run.style.contains(.code), run.text.contains("://"), let links else { return [run] }
        let text = run.text as NSString
        var result = [Run]()
        var start = 0
        for match in links.matches(in: run.text, range: NSRange(location: 0, length: text.length)) {
            guard let url = webLink(match.url) else { continue }
            if match.range.location > start {
                result.append(Run(text: text.substring(with: NSRange(location: start, length: match.range.location - start)),
                                  style: run.style))
            }
            result.append(Run(text: text.substring(with: match.range), style: run.style, link: url))
            start = NSMaxRange(match.range)
        }
        if start < text.length { result.append(Run(text: text.substring(from: start), style: run.style)) }
        return result
    }

    package static func matrix(_ text: String, html: String?) -> MessageFormatting? {
        if let html, html.utf8.count <= 65_536, let runs = MatrixMarkup.read(html) {
            return MessageFormatting(runs: runs.flatMap(linked))
        }
        guard text.utf8.count <= 65_536, text.contains("://") else { return nil }
        let runs = linked(Run(text: text))
        return runs.contains { $0.link != nil } ? MessageFormatting(runs: runs) : nil
    }

    // Live sends use the SDK's Markdown conversion. Simulate inline Markdown only in local previews.
    static func preview(_ text: String) -> MessageFormatting? {
        guard text.utf8.count <= 16_384, text.contains(where: { "*_~`[".contains($0) }),
              let value = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else { return matrix(text, html: nil) }
        let runs = value.runs.flatMap { run in
            linked(Run(text: String(value[run.range].characters), style: run.inlinePresentationIntent ?? [],
                       link: webLink(run.link)))
        }
        return MessageFormatting(runs: runs)
    }
}

// A restricted reader for the SDK's sanitized Matrix markup. No HTML renderer, external
// entity resolution, images or embedded content. Malformed markup uses the text fallback.
private final class MatrixMarkup: NSObject, XMLParserDelegate {
    private struct Style {
        var traits: InlinePresentationIntent = []
        var link: URL?
        var hidden = false
    }
    private var stack = [Style]()
    private var style = Style()
    private var runs = [MessageFormatting.Run]()
    private var pendingBreak = false
    private var excessive = false

    static func read(_ html: String) -> [MessageFormatting.Run]? {
        guard !html.contains("<!"), !html.contains("<?") else { return nil }
        let input = html.replacingOccurrences(of: "<br>", with: "<br/>")
            .replacingOccurrences(of: "<hr>", with: "<hr/>")
            .replacingOccurrences(of: "&nbsp;", with: "&#160;")
        let parser = XMLParser(data: Data("<root>\(input)</root>".utf8))
        let reader = MatrixMarkup()
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), !reader.excessive, !reader.runs.isEmpty else { return nil }
        return reader.runs
    }

    private func append(_ text: String) {
        guard !style.hidden, !text.isEmpty else { return }
        if pendingBreak {
            guard !text.allSatisfy(\.isWhitespace) else { return }
            if let last = runs.last, !last.text.hasSuffix("\n") { runs.append(.init(text: "\n")) }
            pendingBreak = false
        }
        if let last = runs.indices.last, runs[last].style == style.traits, runs[last].link == style.link {
            runs[last].text.append(text)
        } else {
            runs.append(.init(text: text, style: style.traits, link: style.link))
        }
    }

    private static let blocks = ["p", "div", "pre", "blockquote", "li", "h1", "h2", "h3", "h4", "h5", "h6"]

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        guard stack.count < 64, runs.count < 1024 else {
            excessive = true
            parser.abortParsing()
            return
        }
        stack.append(style)
        guard !style.hidden else { return }
        if Self.blocks.contains(name) { pendingBreak = true }
        switch name {
        case "mx-reply", "script", "style", "iframe", "object": style.hidden = true
        case "b", "strong", "h1", "h2", "h3", "h4", "h5", "h6": style.traits.insert(.stronglyEmphasized)
        case "i", "em": style.traits.insert(.emphasized)
        case "code", "pre": style.traits.insert(.code)
        case "s", "del", "strike": style.traits.insert(.strikethrough)
        case "a": style.link = MessageFormatting.webLink(attributes["href"].flatMap { URL(string: $0) })
        case "br", "hr":
            pendingBreak = false
            append("\n")
        case "li": append("• ")
        case "blockquote": append("› ")
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        // Markdown also emits a source newline after a hard break.
        if !style.traits.contains(.code), runs.last?.text.hasSuffix("\n") == true, string.hasPrefix("\n") {
            append(String(string.dropFirst()))
        } else {
            append(string)
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard let previous = stack.popLast() else { return }
        if !style.hidden && Self.blocks.contains(name) { pendingBreak = true }
        style = previous
    }
}
