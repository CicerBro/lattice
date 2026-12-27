import AppKit
import LatticeKit
import SwiftUI

struct RoomSwitcher: View {
    let chat: Chat
    @ViewState private var query = ""
    @ViewState private var selection: String?

    private var matches: [Channel] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if term.isEmpty { return chat.rooms }
        var exact = [Channel](), partial = [Channel]()
        for room in chat.rooms {
            if room.title.localizedCaseInsensitiveCompare(term) == .orderedSame { exact.append(room) }
            else if room.title.localizedCaseInsensitiveContains(term) || room.id.localizedCaseInsensitiveContains(term) {
                partial.append(room)
            }
        }
        return exact + partial
    }

    private func open(_ room: Channel, inNewTab: Bool = false) {
        chat.switchingRooms = false
        chat.filter = ""
        chat.select(room.id, inNewTab: inNewTab)
    }

    var body: some View {
        let rooms = matches
        let current = rooms.first { $0.id == selection } ?? rooms.first
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ink.secondary)
                RoomQuery(text: $query, move: { step in
                    guard !rooms.isEmpty else { return }
                    let index = rooms.firstIndex { $0.id == current?.id } ?? 0
                    selection = rooms[(index + step + rooms.count) % rooms.count].id
                }, submit: {
                    if let current { open(current) }
                }, cancel: { chat.switchingRooms = false })
                Button { chat.switchingRooms = false } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(Ink.secondary).accessibilityLabel("Close")
            }
            .padding(.horizontal, 12).frame(height: 44).background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
            .onChange(of: query) { selection = nil }
            if rooms.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(rooms) { room in
                                Button { open(room, inNewTab: NSEvent.opensRoomInNewTab) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: room.channelSymbol).frame(width: 20)
                                        Text(room.title).lineLimit(1)
                                        Spacer()
                                        if room.id == current?.id { Image(systemName: "return") }
                                        if room.mentions > 0 { UnreadBadge(count: room.mentions, mention: true) }
                                        else if room.unread > 0 { UnreadBadge(count: room.unread) }
                                    }
                                    .padding(.horizontal, 12).frame(height: 36)
                                    .background(current?.id == room.id ? Ink.selected : .clear,
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).pointerStyle(.link)
                                .contextMenu { SidebarMenu(chat: chat, target: .room(room.id)) }
                                .accessibilityAddTraits(current?.id == room.id ? .isSelected : [])
                            }
                        }
                    }
                    .onChange(of: current?.id) { _, value in
                        if let value { reader.scrollTo(value) }
                    }
                }
            }
            Text("↑ ↓  Select      ↩  Open      Esc  Close")
                .font(.callout).foregroundStyle(Ink.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(16).frame(width: 488, height: 408).background(Ink.canvas)
    }
}

// Handle navigation through AppKit's field editor, including when a text view
// in the underlying conversation was the first responder.
private struct RoomQuery: NSViewRepresentable {
    @Binding var text: String
    let move: (Int) -> Void
    let submit, cancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = QueryField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.placeholderString = "Search all rooms and direct messages"
        field.setAccessibilityLabel("Find a room")
        field.font = .systemFont(ofSize: 16)
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ view: NSTextField, context: Context) { context.coordinator.owner = self }

    final class QueryField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.initialFirstResponder = self
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.window?.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: RoomQuery
        init(_ owner: RoomQuery) { self.owner = owner }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { owner.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch command {
            case #selector(NSResponder.moveDown(_:)): owner.move(1)
            case #selector(NSResponder.moveUp(_:)): owner.move(-1)
            case #selector(NSResponder.insertNewline(_:)): owner.submit()
            case #selector(NSResponder.cancelOperation(_:)): owner.cancel()
            default: return false
            }
            return true
        }
    }
}
