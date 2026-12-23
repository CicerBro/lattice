import Foundation
import LatticeKit

func checkRoomSearch() async {
    let chat = Chat()
    chat.demo()
    let find = RoomFind()
    chat.find = find
    find.query = "studio JOURNAL"
    await find.update(chat.posts)
    let before = chat.posts.count
    guard find.matches.isEmpty else { exit(61) }
    find.request = UUID()
    await find.searchOlder(in: chat)
    guard chat.posts.count == before + 40, find.matches.count == 40,
          find.current == chat.posts[39].id else { exit(62) }
    let missing = await chat.loadHistory { _ in false }
    guard !missing, chat.posts.count == before + 240 else { exit(63) }
    let cancelled = Task { await chat.loadHistory { _ in false } }
    cancelled.cancel()
    guard !(await cancelled.value), chat.posts.count == before + 240 else { exit(64) }
    print("PASS search older pages, first result, page bound and cancellation")
}
