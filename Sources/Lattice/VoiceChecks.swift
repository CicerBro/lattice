import Foundation

func checkVoiceSession() async {
    let chat = Chat()
    chat.demo()
    let call = chat.voice
    guard let text = chat.current, let lounge = chat.rooms.first(where: { $0.isVoice }) else { exit(70) }
    call.join(text, in: chat, video: true)
    call.join(lounge, in: chat, video: true)
    chat.select(lounge.id)
    guard call.room == nil, call.phase == .idle, call.media == nil else { exit(71) }
    call.join(lounge, in: chat, video: false)
    call.join(lounge, in: chat, video: true)
    guard call.phase == .connected, call.preview, call.microphone, !call.camera, call.media == nil else { exit(72) }
    chat.select(text.id)
    call.toggleMicrophone()
    call.toggleCamera()
    guard call.room?.id == lounge.id, !call.microphone, call.camera else { exit(73) }
    await call.leave()
    await call.leave()
    guard call.room == nil, !call.camera, !call.microphone, call.phase == .idle else { exit(74) }
    chat.select(lounge.id)
    call.join(lounge, in: chat, video: true)
    await chat.end()
    guard call.phase == .idle, call.media == nil else { exit(75) }
    print("PASS voice preview joins only on request, survives room switches and leaves on logout without loading media")
}
