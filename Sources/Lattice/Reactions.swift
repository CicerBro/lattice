import SwiftUI
import LatticeKit

extension EmojiCount {
    var actionLabel: String { mine ? "Remove your reaction" : "Add your reaction" }

    func tooltip(members: RoomMembers?) -> String {
        let people = senders.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.map { id, date in
            let name = members?.person(id).name ?? id
            let who = name == id ? id : "\(name) (\(id))"
            return "\(who) · \(date.formatted(date: .abbreviated, time: .standard))"
        }
        return (["\(key)  \(count)"] + people + ["", actionLabel]).joined(separator: "\n")
    }
}

final class Reactions: NSView, NSViewToolTipOwner {
    private(set) weak var popover: NSPopover?
    var eventID: String? {
        didSet { if oldValue != eventID { popover?.close() } }
    }
    var toggle: ((String) -> Void)?
    private weak var members: RoomMembers?
    private var counts = [EmojiCount]()
    private var chips = [NSButton]()

    func set(_ values: [EmojiCount], members: RoomMembers?) {
        self.members = members
        if !values.isEmpty { members?.load() }
        guard counts != values else { return }
        counts = values
        chips.forEach { $0.removeFromSuperview() }
        chips = []
        for entry in values.prefix(6) {
            let chip = PointingButton(title: "\(entry.key.prefix(8))  \(entry.count)", target: self, action: #selector(clicked))
            chip.tag = chips.count
            chip.isBordered = false
            chip.font = .systemFont(ofSize: 13, weight: .medium)
            chip.wantsLayer = true
            chip.layer?.cornerRadius = 7
            chip.layer?.backgroundColor = (entry.mine ? NSColor.systemIndigo.withAlphaComponent(0.30) :
                                         NSColor.secondaryLabelColor.withAlphaComponent(0.16)).cgColor
            chip.layer?.borderWidth = entry.mine ? 1 : 0
            chip.layer?.borderColor = NSColor.systemIndigo.cgColor
            chip.setAccessibilityLabel("\(entry.key) · \(entry.count) · \(entry.actionLabel)")
            let width = min(100, max(48, chip.intrinsicContentSize.width + 16))
            chip.setFrameSize(NSSize(width: width, height: 24))
            chip.addToolTip(chip.bounds, owner: self, userData: nil)
            chips.append(chip)
            addSubview(chip)
        }
        if !values.isEmpty {
            let more = PointingButton(title: "＋", target: self, action: #selector(showMenu(_:)))
            more.isBordered = false
            more.setFrameSize(NSSize(width: 24, height: 24))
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
            let width = button.frame.width
            button.isHidden = button !== chips.last && x + width > bounds.width - 32
            if !button.isHidden {
                button.setFrameOrigin(NSPoint(x: x, y: 0))
                x += width + 6
            }
        }
    }

    // Resolve names at hover time so a roster update doesn't require rebuilding the row.
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        guard let button = view as? NSButton, counts.indices.contains(button.tag) else { return "" }
        return counts[button.tag].tooltip(members: members)
    }

    @objc private func clicked(_ button: NSButton) {
        if counts.indices.contains(button.tag) { toggle?(counts[button.tag].key) }
    }

    @objc func showMenu(_ sender: NSView) {
        if let popover, popover.isShown { popover.close(); return }
        guard let toggle, eventID != nil else { return }
        let card = NSPopover()
        card.behavior = .transient
        let picker = EmojiPicker(reactions: counts, members: members) { [weak card] key in
            card?.close()
            toggle(key)
        }
        card.contentViewController = NSHostingController(rootView: picker)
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
                entries[i].senders[user] = entries[i].mine ? nil : Date()
                if entries[i].count == 0 { entries.remove(at: i) }
            } else {
                entries.append(EmojiCount(key, senders: [user: Date()], user: user))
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
