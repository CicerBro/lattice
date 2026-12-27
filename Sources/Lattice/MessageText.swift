import AppKit
import LatticeKit

enum MessageText {
    static func configure(_ field: NSTextField, with post: Post) {
        if let formatting = post.formatting {
            field.allowsEditingTextAttributes = true
            field.attributedStringValue = attributed(formatting)
        } else {
            field.allowsEditingTextAttributes = false
            field.stringValue = post.text
            field.font = ChatType.body
            field.textColor = .labelColor
        }
        field.window?.invalidateCursorRects(for: field)
    }

    static func height(of post: Post, width: CGFloat) -> CGFloat {
        let size = NSSize(width: width, height: .greatestFiniteMagnitude)
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let rect: NSRect
        if let formatting = post.formatting {
            rect = attributed(formatting).boundingRect(with: size, options: options)
        } else {
            rect = (post.text as NSString).boundingRect(with: size, options: options, attributes: [.font: ChatType.body])
        }
        return max(20, ceil(rect.height))
    }

    private static func attributed(_ formatting: MessageFormatting) -> NSAttributedString {
        let output = NSMutableAttributedString()
        for run in formatting.runs {
            let weight: NSFont.Weight = run.style.contains(.stronglyEmphasized) ? .bold : .regular
            var font = run.style.contains(.code) ? NSFont.monospacedSystemFont(ofSize: 15, weight: weight)
                                                  : ChatType.font(16, weight: weight)
            if run.style.contains(.emphasized) { font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            if run.style.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if run.style.contains(.code) { attributes[.backgroundColor] = NSColor.quaternaryLabelColor }
            if let link = run.link {
                attributes[.link] = link
                attributes[.cursor] = NSCursor.pointingHand // The field editor takes over during selection.
                attributes[.toolTip] = link.absoluteString
                attributes[.foregroundColor] = NSColor.linkColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            output.append(NSAttributedString(string: run.text, attributes: attributes))
        }
        return output
    }
}
