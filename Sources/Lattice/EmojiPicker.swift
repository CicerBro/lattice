import SwiftUI
import LatticeKit

/// Used in both the composer and message reactions. The system palette inserts into the field.
struct EmojiPicker: View {
    var reactions: [EmojiCount] = []
    var members: RoomMembers?
    let select: (String) -> Void
    @ViewState private var custom = ""
    @ViewState private var group = 0
    @FocusState private var entering: Bool

    private static let groups = [
        ("Favourites", "star", "👍 ❤️ 😂 🎉 🔥 👀 ✅ 🚀 🙏 👎 😮 😢 🙌 🫶 💯 🌟 👏 🥰 💡 ☕️ 🎯 🤔 🥳 🫡"),
        ("Faces", "face.smiling", "😀 😃 😁 😆 😅 🤣 🥲 😊 😇 🙃 😉 😍 😘 😋 🤓 😎 🥹 😭 😤 🤯 😱 🫠 😴 🤗"),
        ("Gestures", "hand.wave", "👋 🤚 💪 🤞 🫰 ✌️ 🤟 🤘 🤙 👉 👈 👆 👇 ☝️ 🫵 👌 🙏 👐 👏 🤝 🫶 ✍️ 🤷 🤦"),
        ("Symbols", "heart", "💜 💙 💚 💛 🧡 🩷 🖤 🤍 💔 💖 ❣️ ✔️ ❌ ⚠️ ❗️ ❓ 💬 ✨ ⭐️ 💥 💫 🌈 🏆 🎁")
    ]

    private var value: String { custom.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var allowed: Bool {
        !value.isEmpty && value.utf8.count <= 256 && !value.contains(where: \.isNewline)
    }

    var body: some View {
        VStack(spacing: 12) {
            if !reactions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(reactions, id: \.key) { entry in
                            Button { select(entry.key) } label: {
                                Text("\(entry.key.prefix(8))  \(entry.count)").lineLimit(1)
                                    .padding(.horizontal, 8).frame(height: 28)
                                    .background(entry.mine ? Color.indigo.opacity(0.32) : Color.secondary.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: 8))
                            }.buttonStyle(.plain).pointerStyle(.link)
                                .help(entry.tooltip(members: members))
                        }
                    }
                }.frame(height: 32)
            }
            Picker("Emoji", selection: $group) {
                ForEach(Self.groups.indices, id: \.self) { i in
                    Image(systemName: Self.groups[i].1).tag(i).accessibilityLabel(Self.groups[i].0)
                }
            }.labelsHidden().pickerStyle(.segmented)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                ForEach(Self.groups[group].2.components(separatedBy: " "), id: \.self) { emoji in
                    Button { select(emoji) } label: {
                        Text(emoji).font(.system(size: 22)).frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).pointerStyle(.link)
                }
            }
            Divider()
            HStack(spacing: 8) {
                TextField("Type or paste a custom emoji", text: $custom)
                    .focused($entering)
                    .onSubmit { if allowed { select(value) } }
                Button {
                    entering = true
                    DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
                } label: {
                    Image(systemName: "face.smiling")
                }.help("Open the macOS emoji picker")
                Button { select(value) } label: { Image(systemName: "checkmark") }
                    .help("Use custom emoji").disabled(!allowed)
            }
        }
        .padding(12)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}
