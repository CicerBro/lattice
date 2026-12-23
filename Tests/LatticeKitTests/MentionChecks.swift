import Foundation
import LatticeKit

func checkMentions() throws {
    let subject = "🦊 @mi has joined"
    let range = (subject as NSString).range(of: "@mi")
    let selection = NSRange(location: NSMaxRange(range), length: 0)
    let query = Mention.query(in: subject, selection: selection)
    require(query?.range == range && query?.filter == "mi", "mention completion at a UTF-16 caret")
    require(Mention.query(in: "mail@mi", selection: selection) == nil &&
        Mention.query(in: subject, selection: range) == nil, "no completion inside email or selection")
    let text = "Hi @mira:studio.local, @theo:127.0.0.1:8008 and @mira:studio.local!"
    require(Mention.ids(in: text) == ["@mira:studio.local", "@theo:127.0.0.1:8008"],
            "Matrix mentions deduplicate and preserve server ports")
    require(Mention.ids(in: "me@example.org @room @invalid: `code @name:studio.local`").isEmpty,
            "ignore email, broadcast, incomplete IDs and code")
}
