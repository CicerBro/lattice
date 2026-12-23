import SwiftUI

struct VoiceStage: View {
    let call: VoiceSession
    let pictures: Pictures
    @ViewState private var visible = false

    private var participants: [CallParticipant] {
        if call.preview {
            return [
                CallParticipant(id: "@robin:studio.local", name: "Robin", muted: !call.microphone,
                                camera: call.camera, speaking: false, isLocal: true),
                CallParticipant(id: "mira", name: "Mira", muted: false, camera: false, speaking: true, isLocal: false),
                CallParticipant(id: "theo", name: "Theo", muted: true, camera: false, speaking: false, isLocal: false),
                CallParticipant(id: "jules", name: "Jules", muted: false, camera: false, speaking: false, isLocal: false)
            ]
        }
        return call.media?.participants ?? []
    }

    var body: some View {
        let people = participants
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "waveform").foregroundStyle(.green)
                Text(call.preview ? "Preview · Camera and microphone are off" : "Voice connected")
                    .fontWeight(.medium)
                Spacer()
                Label("\(people.count)", systemImage: "person.2.fill")
                    .foregroundStyle(Ink.secondary).accessibilityLabel("\(people.count) participants")
            }.font(.system(size: 14, design: .rounded))
            GeometryReader { proxy in
                let capacity = max(1, Int((proxy.size.width + 12) / 260))
                let columns = max(1, min(people.count, people.count <= 4 ? min(2, capacity) : capacity))
                // Keep small calls entirely visible on wide windows. Larger rooms scroll
                // once shrinking the tiles further would make them hard to read.
                let rows = max(1, (people.count + columns - 1) / columns)
                let height = (proxy.size.height - CGFloat(rows - 1) * 12) / CGFloat(rows)
                let gridWidth = CGFloat(columns) * max(240, height * 16 / 9) + CGFloat(columns - 1) * 12
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
                              spacing: 12) {
                        ForEach(people) { person in
                            VoicePerson(person: person, call: call, pictures: pictures, visible: visible)
                        }
                    }
                    .frame(width: min(proxy.size.width, gridWidth))
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .background(WindowVisibility(visible: $visible))
            }
        }
    }
}

private struct VoicePerson: View {
    let person: CallParticipant
    let call: VoiceSession
    let pictures: Pictures
    let visible: Bool
    @ViewState private var onScreen = false

    var body: some View {
        let name = person.isLocal ? "You" : (person.name.isEmpty ? person.id : person.name)
        RoundedRectangle(cornerRadius: 16)
            .fill(Ink.box)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Avatar(pictures: pictures, url: call.preview ? person.id : nil, title: name, size: 72)
                if visible && onScreen && call.camera && person.camera, let media = call.media {
                    VideoTile(media: media, participant: person)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
                }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 8) {
                    if person.muted {
                        Image(systemName: "mic.slash.fill").foregroundStyle(.red).accessibilityLabel("Muted")
                    }
                    Text(name).lineLimit(1)
                }
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8)
                .background(.black.opacity(0.60), in: Capsule())
                .padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                if person.speaking {
                    RoundedRectangle(cornerRadius: 16).strokeBorder(.green, lineWidth: 2)
                }
            }
            .onScrollVisibilityChange(threshold: 0.01) { onScreen = $0 }
    }
}

// Stop receiving video while a call is minimized or its window is fully covered.
// The scroll visibility callback alone can still report visible rows in either case.
private struct WindowVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> Observer {
        let view = Observer()
        view.report = { visible = $0 }
        return view
    }

    func updateNSView(_ view: Observer, context: Context) {}

    final class Observer: NSView {
        var report: ((Bool) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(update),
                    name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            Task { [weak self] in self?.update() }
        }

        @objc private func update() {
            report?(window?.occlusionState.contains(.visible) == true)
        }
    }
}
