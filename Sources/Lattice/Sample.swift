import Foundation
import LatticeKit

enum Sample {
    static let rooms = [
        Channel("general", "general", "Studio chat, updates and good ideas"),
        Channel("announcements", "announcements", "A few things worth sharing"),
        Channel("design", "design", "Works in progress"),
        Channel("development", "development", "Builds and releases"),
        Channel("feedback", "feedback", "What did we miss?"),
        Channel("photography", "photography", "Out in the world"),
        {
            var room = Channel("studio-lounge", "Lounge")
            room.isVoice = true
            return room
        }(),
        Channel("music", "music", "On repeat"),
        Channel("weekend", "weekend", "Off the clock"),
        Channel("book-club", "Book club", "What are you reading?"),
        {
            var room = Channel("mira-direct", "Mira", avatar: "mira")
            room.isDirect = true
            return room
        }()
    ]
    static func messages(_ room: Channel) -> [Post] {
        let lines = room.isDirect ? [
            ("Mira", "Hey Robin, did you see the new prints?"),
            ("Robin", "Yes! The **green hills** looked great."),
            ("Mira", "I’ll bring one for you tomorrow. See you then!")
        ] : room.id == "general" ? [
            ("Mira", "Morning! Is anyone else in the studio today?"),
            ("Theo", "I’ll be in around ten. I have the prints from yesterday."),
            ("Theo", "The blue came out so well on the matte paper."),
            ("Jules", "Save me one of the night shots please 🌙"),
            ("Robin", "I’m at the big table by the windows. There’s a stack of envelopes here too."),
            ("Mira", "Perfect. Did we settle on a cover?"),
            ("Jules", "I put the last two versions in #design. My vote is the green hills."),
            ("Theo", "Same here. The shadows look like little brush strokes."),
            ("Mira", "Hills it is! I’ll let the printer know."),
            ("Mira", "Coffee before we start?"),
            ("Robin", "Yes please! ☕️")
        ] : [("Mira", "Welcome to #\(room.title)!"), ("Jules", room.topic + " 🎈")]
        var result = lines.enumerated().map { index, pair in
            let id = room.id + String(index)
            let parent = index == 5 ? 4 : index == 7 ? 6 : nil
            let quote = parent.map { i in
                Quote(room.id + String(i), lines[i].0 == "Robin" ? "@robin:studio.local" : lines[i].0.lowercased(),
                      lines[i].0, lines[i].1)
            }
            var post = Post(id, pair.0 == "Robin" ? "@robin:studio.local" : pair.0.lowercased(), pair.0, pair.1,
                        Date().addingTimeInterval(Double(index - lines.count) * 120), eventID: id, quote: quote)
            if room.id == "general" && index == 6 {
                let photo = URL(filePath: "/System/Library/Desktop Pictures/Sonoma.heic")
                if FileManager.default.fileExists(atPath: photo.path) { post.attachment = Attachment(local: photo) }
            }
            if room.id == "general" && index == 7 {
                let robin = "@robin:studio.local", mira = "@mira:studio.local", jules = "@jules:studio.local"
                post.reactions = [
                    EmojiCount("❤️", senders: [mira: post.date + 12, jules: post.date + 25, robin: post.date + 42], user: robin),
                    EmojiCount("🔥", senders: [jules: post.date + 18, mira: post.date + 30], user: robin),
                    EmojiCount("👍", senders: [mira: post.date + 49], user: robin)
                ]
            }
            post.editable = pair.0 == "Robin"
            post.receiptID = id
            if room.id == "general" && index == 10 {
                post.readers = [MessageReader("@mira:studio.local", date: post.date.addingTimeInterval(84)),
                                MessageReader("@theo:studio.local", date: post.date.addingTimeInterval(12))]
            }
            post.avatar = post.sender
            post.quote?.avatar = quote?.sender
            return post
        }
        if room.id == "general" {
            var marker = Post("read-marker", "", "", "", .distantPast)
            marker.readMarker = true
            result.insert(marker, at: 8)
        }
        return result
    }

    static func earlier(_ anchor: Date) -> [Post] {
        (1...40).reversed().map { n in
            let name = ["Mira", "Jules", "Theo"][n % 3]
            let id = UUID().uuidString
            return Post(id, name.lowercased(), name,
                        "Studio journal · Entry \(n)\n\(rooms[n % rooms.count].topic)",
                        anchor.addingTimeInterval(-Double(n) * 300), eventID: id)
        }
    }
}
