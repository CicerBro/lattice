import SwiftUI

/// The button belongs to a reusable row. The open card owns a snapshot of the sender.
final class SenderButton: NSButton {
    private var profile: SenderCard?
    private(set) weak var popover: NSPopover?

    init() {
        super.init(frame: .zero)
        isBordered = false
        alignment = .left
        lineBreakMode = .byTruncatingTail
        target = self
        action = #selector(showProfile)
    }

    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() {
        super.resetCursorRects()
        if isEnabled { addCursorRect(visibleRect, cursor: .pointingHand) }
    }

    func configure(name: String, sender: String, avatar: String?, pictures: Pictures,
                   tint: NSColor, quoted: Bool = false) {
        let title = quoted && !name.hasPrefix("@") && !sender.isEmpty ? "@" + name : name
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: ChatType.font(quoted ? 14 : 16, weight: .medium),
            .foregroundColor: tint
        ])
        let id = !sender.isEmpty && !sender.hasPrefix("@") && pictures.account == nil
            ? "@\(sender):studio.local" : sender
        if id != profile?.id { popover?.close() }
        profile = id.isEmpty ? nil : SenderCard(name: name, id: id, avatar: avatar, pictures: pictures)
        let wasEnabled = isEnabled
        isEnabled = profile != nil
        toolTip = profile?.id
        setAccessibilityLabel(isEnabled ? "Show profile for \(name)" : name)
        if wasEnabled != isEnabled { window?.invalidateCursorRects(for: self) }
    }

    @objc private func showProfile() {
        guard let profile else { return }
        if let popover, popover.isShown { popover.close(); return }
        let card = NSPopover()
        card.behavior = .transient
        card.contentViewController = NSHostingController(rootView: profile)
        card.show(relativeTo: bounds, of: self, preferredEdge: .maxX)
        popover = card
    }
}

private struct SenderCard: View {
    let name, id: String
    let avatar: String?
    let pictures: Pictures

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Avatar(pictures: pictures, url: avatar, title: name, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(.headline).lineLimit(2)
                    Text(id).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
                }
            }
            Divider()
            Button("Copy Matrix ID", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(id, forType: .string)
            }
        }
        .padding(16).frame(width: 288, alignment: .leading)
    }
}
