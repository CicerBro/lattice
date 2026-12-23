import SwiftUI
import LatticeKit

final class Reactions: NSView {
    private(set) weak var popover: NSPopover?
    var eventID: String? {
        didSet { if oldValue != eventID { popover?.close() } }
    }
    var toggle: ((String) -> Void)?
    private var counts = [EmojiCount]()
    private var chips = [NSButton]()

    func set(_ values: [EmojiCount]) {
        guard counts != values else { return }
        counts = values
        chips.forEach { $0.removeFromSuperview() }
        chips = []
        for entry in values.prefix(6) {
            let chip = NSButton(title: "\(entry.key.prefix(8))  \(entry.count)", target: self, action: #selector(clicked))
            chip.tag = chips.count
            chip.isBordered = false
            chip.font = .systemFont(ofSize: 13, weight: .medium)
            chip.wantsLayer = true
            chip.layer?.cornerRadius = 7
            chip.layer?.backgroundColor = (entry.mine ? NSColor.systemIndigo.withAlphaComponent(0.30) :
                                         NSColor.secondaryLabelColor.withAlphaComponent(0.16)).cgColor
            chip.layer?.borderWidth = entry.mine ? 1 : 0
            chip.layer?.borderColor = NSColor.systemIndigo.cgColor
            chip.toolTip = entry.mine ? "Remove your reaction" : "Add your reaction"
            chip.setAccessibilityLabel("\(entry.key) · \(entry.count) · \(chip.toolTip ?? "")")
            chips.append(chip)
            addSubview(chip)
        }
        if !values.isEmpty {
            let more = NSButton(title: "＋", target: self, action: #selector(showMenu(_:)))
            more.isBordered = false
            more.toolTip = "More reactions"
            chips.append(more)
            addSubview(more)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        for button in chips {
            let last = button === chips.last
            let width = last ? 24 : min(100, max(48, button.intrinsicContentSize.width + 16))
            button.isHidden = !last && x + width > bounds.width - 32
            if !button.isHidden {
                button.frame = NSRect(x: x, y: 0, width: width, height: 24)
                x += width + 6
            }
        }
    }

    @objc private func clicked(_ button: NSButton) {
        if counts.indices.contains(button.tag) { toggle?(counts[button.tag].key) }
    }

    @objc func showMenu(_ sender: NSView) {
        if let popover, popover.isShown { popover.close(); return }
        guard let toggle, eventID != nil else { return }
        let card = NSPopover()
        card.behavior = .transient
        card.contentViewController = NSHostingController(rootView: EmojiPicker(reactions: counts) { [weak card] key in
            card?.close()
            toggle(key)
        })
        card.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
        popover = card
    }
}

extension Chat {
    func react(to event: String, key: String) {
        guard selected != nil, let index = posts.firstIndex(where: { $0.eventID == event }) else { return }
        if preview {
            var entries = posts[index].reactions
            if let i = entries.firstIndex(where: { $0.key == key }) {
                entries[i].mine.toggle()
                entries[i].count += entries[i].mine ? 1 : -1
                if entries[i].count == 0 { entries.remove(at: i) }
            } else {
                entries.append(EmojiCount(key, 1, mine: true))
            }
            posts[index].reactions = entries
            savePreviewHistory()
        } else if let active {
            Task {
                do { try await active.react(event, key: key) }
                catch { if self.active === active { notice = "Couldn’t update your reaction." } }
            }
        }
    }
}
