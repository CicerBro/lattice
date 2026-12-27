import SwiftUI
import LatticeKit

struct VoicePanel: View {
    let chat: Chat
    let room: Channel
    private var call: VoiceSession { chat.voice }

    var body: some View {
        VStack(spacing: 16) {
            if call.room?.id == room.id {
                if call.phase == .connected {
                    VoiceStage(call: call, pictures: chat.pictures)
                    if let message = call.message { Text(message).foregroundStyle(Ink.secondary) }
                    VoiceControls(call: call, compact: false)
                } else {
                    ProgressView().controlSize(.small)
                    Text(call.phase.rawValue)
                    if call.phase == .joining {
                        Button("Cancel") { Task { await call.leave() } }
                    }
                }
            } else {
                lobby
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var lobby: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform")
                .font(.system(size: 36, weight: .medium))
                .foregroundStyle(Ink.accent)
                .frame(width: 84, height: 84)
                .background(Ink.accent.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            Text(room.title).font(.system(size: 24, weight: .semibold, design: .rounded)).lineLimit(2)
            if let active = call.room {
                Text("Leave your current call before joining another channel.")
                Button("Return to \(active.title)") { chat.select(active.id, inNewTab: NSEvent.opensRoomInNewTab) }
                    .contextMenu { OpenRoomInNewTab(chat: chat, id: active.id) }
            } else if chat.roomError {
                Button("Retry opening this room") { chat.openSelectedRoom() }
            } else if chat.active?.encrypted == true {
                Text("Calls in encrypted rooms require end-to-end media encryption, which Lattice doesn’t support yet.")
                    .foregroundStyle(Ink.secondary)
            } else if !chat.preview && chat.active == nil {
                ProgressView().controlSize(.small)
            } else {
                Text("Join with your microphone on, without ringing anyone.")
                    .foregroundStyle(Ink.secondary)
                if chat.preview {
                    Text("Local preview · Camera and microphone stay off.")
                        .font(.callout).foregroundStyle(Ink.accent)
                } else {
                    Label("The call server can access your audio and video. Calls use transport encryption only.",
                          systemImage: "lock.open")
                    .font(.callout).foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 384)
                }
                HStack(spacing: 12) {
                    join("Join audio only", icon: "mic.fill", video: false)
                    join("Join with video", icon: "video.fill", video: true)
                }
                if let message = call.message(for: room) {
                    Text(message).font(.callout).foregroundStyle(Ink.secondary).textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: 440)
    }

    private func join(_ title: String, icon: String, video: Bool) -> some View {
        Button { call.join(room, in: chat, video: video) } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(video ? Color.primary : .white)
                .padding(.horizontal, 16).frame(height: 40)
                .background(video ? Ink.selected : Color.indigo, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).pointerStyle(.link)
    }
}

/// Keep capture state and the hang-up button visible while browsing another channel.
struct VoiceDock: View {
    let chat: Chat

    var body: some View {
        let call = chat.voice
        if let room = call.room {
            HStack(spacing: 4) {
                Button { chat.select(room.id, inNewTab: NSEvent.opensRoomInNewTab) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(call.preview ? "Preview" : call.phase.rawValue, systemImage: "waveform")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(call.phase == .connected ? Color.green : Ink.secondary)
                        Text(room.title).font(.callout).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).pointerStyle(.link).help("Return to \(room.title)")
                .contextMenu { OpenRoomInNewTab(chat: chat, id: room.id) }
                VoiceControls(call: call, compact: true)
            }
            .padding(.horizontal, 12).frame(height: 56)
            .background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 8)
        }
    }
}

private struct VoiceControls: View {
    let call: VoiceSession
    let compact: Bool
    var body: some View {
        HStack(spacing: compact ? 4 : 12) {
            if call.phase == .connected {
                control(call.microphone ? "mic.fill" : "mic.slash.fill",
                        call.microphone ? "Mute microphone" : "Unmute microphone",
                        tint: call.microphone ? .primary : .red, action: call.toggleMicrophone)
                    .disabled(call.changing)
                control(call.camera ? "video.fill" : "video.slash.fill",
                        call.camera ? "Switch to audio only" : "Turn on camera and receive video",
                        tint: call.camera ? .primary : Ink.secondary, action: call.toggleCamera)
                    .disabled(call.changing)
            }
            control("phone.down.fill", "Disconnect", tint: .white, destructive: true) {
                Task { await call.leave() }
            }.disabled(call.phase == .leaving)
        }
    }

    private func control(_ icon: String, _ title: String, tint: Color, destructive: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: compact ? 14 : 18))
                .foregroundStyle(tint)
                .frame(width: compact ? 32 : 48, height: compact ? 32 : 48)
                .background(destructive ? Color(red: 0.79, green: 0.16, blue: 0.22) : Ink.selected, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).pointerStyle(.link).help(title).accessibilityLabel(title)
    }
}
