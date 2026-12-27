import AVKit
import LatticeKit

func checkPlayback(_ chat: Chat, content: NSView, video: URL, snapshot: String) async {
    chat.chooseSpace("listening")
    chat.select("music")
    let audio = URL(filePath: "/System/Library/Sounds/Glass.aiff")
    chat.posts[0].attachment = Attachment(local: audio)
    chat.posts[0].text = "Listen to this sample."
    chat.posts[1].attachment = Attachment(local: video)
    chat.posts[1].text = "Here’s the video."
    try? await Task.sleep(for: .milliseconds(500))
    guard let table = content.find(NSTableView.self) else { exit(47) }
    capture(content, at: snapshot)
    func play(_ row: Int) async -> InlinePlayback {
        guard let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? MessageCell,
              let controls = cell.playback else { print("FAIL playback row", row); exit(48) }
        controls.begin()
        for _ in 0..<100 {
            if let player = controls.player, player.status == .readyToPlay, player.currentTime().seconds > 0 {
                player.pause()
                return controls
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        print("FAIL playback", row)
        exit(49)
    }
    let sound = await play(1)
    let movie = await play(2)
    guard sound.player == nil, let player = movie.player else { exit(51) }
    await player.seek(to: CMTime(seconds: 2, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    guard abs(player.currentTime().seconds - 2) < 0.1 else { exit(52) }
    guard let view = movie.find(AVPlayerView.self) else { exit(53) }
    for _ in 0..<50 {
        if view.isReadyForDisplay { break }
        try? await Task.sleep(for: .milliseconds(50))
    }
    guard view.isReadyForDisplay else { print("FAIL no decoded video frame"); exit(54) }
    print("PASS inline audio, video, pause, seek and single player")
}
