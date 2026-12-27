import SwiftUI
import LatticeKit

/// Only rows with receipts create a hosting view. The whole stack is one click target.
final class ReadReceipts: NSButton {
    private let faces: NSHostingView<ReaderFaces>
    private(set) weak var popover: NSPopover?

    static func width(for count: Int) -> CGFloat {
        switch count {
        case 0: 0
        case 1...3: 24 + CGFloat(count - 1) * 16
        default: 84
        }
    }

    init(readers: [MessageReader], members: RoomMembers, pictures: Pictures) {
        faces = NSHostingView(rootView: ReaderFaces(readers: readers, members: members, pictures: pictures))
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(showReaders)
        let label = readers.count == 1 ? "Read by 1 person" : "Read by \(readers.count) people"
        toolTip = label
        setAccessibilityLabel(label)
        faces.sizingOptions = []
        addSubview(faces)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .cursorUpdate, .activeInKeyWindow],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        faces.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func cursorUpdate(with event: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { popover?.close() }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func showReaders() {
        if let popover, popover.isShown { popover.close(); return }
        let card = NSPopover()
        card.behavior = .transient
        card.contentViewController = NSHostingController(rootView: ReaderList(faces: faces.rootView))
        card.show(relativeTo: bounds, of: self, preferredEdge: .minX)
        popover = card
    }
}

private struct ReaderFaces: View {
    let readers: [MessageReader]
    let members: RoomMembers
    let pictures: Pictures

    func avatar(_ reader: MessageReader, size: CGFloat) -> some View {
        let person = members.person(reader.id)
        return Avatar(pictures: pictures, url: person.avatar,
                      title: String(person.name.drop(while: { $0 == "@" })), size: size)
    }

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: -4) {
                ForEach(readers.prefix(3)) { reader in
                    avatar(reader, size: 20)
                        .overlay(Circle().strokeBorder(Ink.canvas, lineWidth: 1))
                }
            }
            if readers.count > 3 {
                Text("+\(readers.count - 3)").font(.caption.weight(.medium))
                    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .pointerStyle(.link)
        .onAppear { members.load() }
    }
}

private struct ReaderList: View {
    let faces: ReaderFaces

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Read by").font(.headline)
                Spacer()
                Text(faces.readers.count, format: .number).foregroundStyle(.secondary)
            }
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(faces.readers) { reader in
                        let person = faces.members.person(reader.id)
                        HStack(spacing: 8) {
                            faces.avatar(reader, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(person.name).fontWeight(.medium)
                                if person.name != person.id {
                                    Text(person.id).font(.caption).foregroundStyle(.secondary)
                                }
                            }.lineLimit(1).truncationMode(.middle).help(person.id)
                            Spacer(minLength: 4)
                            if let date = reader.date {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(date, style: .time).monospacedDigit()
                                    Text(date, format: .dateTime.day().month(.abbreviated))
                                }
                                .help(date.formatted(date: .complete, time: .standard))
                                .fixedSize()
                            } else {
                                Text("Time unavailable").fixedSize()
                            }
                        }
                        .frame(height: 44)
                    }
                }
            }
            .font(.callout)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(6, faces.readers.count)) * 44)
        }
        .padding(16).frame(width: 320)
    }
}
