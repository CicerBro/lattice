import Foundation
import LatticeKit

func checkReadReceipts() {
    func message(_ id: String, _ sender: String) -> Post {
        var post = Post(id, sender, sender, id, .distantPast, eventID: id)
        post.receiptID = id
        return post
    }

    let reply = message("reply", "Ben")
    let ben = MessageReader("Ben", date: Date(timeIntervalSince1970: 12))
    let jo = MessageReader("Jo", date: Date(timeIntervalSince1970: 13))
    let kim = MessageReader("Kim", date: ben.date)
    var slots = [TimelineSlot(reply), TimelineSlot(message("follow-up", "Ben"), receipts: [ben])]
    require(slots.visiblePosts.allSatisfy { $0.readers.isEmpty }, "no self receipt when earlier history is missing")

    var divider = Post("divider", "", "", "", .distantPast)
    divider.readMarker = true
    let own = message("mine", "Me")
    slots.apply([.insert(0, TimelineSlot(divider)), .insert(0, TimelineSlot(own))])
    let readers = slots.visiblePosts.map(\.readers)
    require(readers == [[MessageReader("Ben", date: nil)], [], [], []],
            "receipt on consecutive replies reaches our message after pagination")

    slots.apply([.append([TimelineSlot(nil, receipts: [jo, ben]), TimelineSlot(message("later", "Me"))])])
    let hidden = slots.visiblePosts
    require(hidden.count == 5 && hidden[3].readers == [MessageReader("Jo", date: nil)] &&
            hidden[0].readers == readers[0] && hidden.last?.readers.isEmpty == true,
            "hidden receipts move back to each reader’s latest eligible row, never forward")

    slots.apply([.set(5, TimelineSlot(message("later", "Me"), receipts: [kim, jo, ben]))])
    let latest = slots.visiblePosts
    require(latest.dropLast().allSatisfy { $0.readers.isEmpty } && latest.last?.readers == [jo, ben, kim],
            "latest positions replace older ones and preserve direct receipt times in stable order")
    slots.apply([.replace([TimelineSlot(own), TimelineSlot(reply)])])
    require(slots.visiblePosts.allSatisfy { $0.readers.isEmpty }, "a reply alone does not create receipts")
}
