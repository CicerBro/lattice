/// Stable identifiers for sidebar preferences, independent of display names.
enum SidebarGroup: String, CaseIterable {
    case home, favourites, people, outside

    var scope: RoomScope {
        switch self {
        case .home: .home
        case .favourites: .favourites
        case .people: .people
        case .outside: .outside
        }
    }

    var detail: String {
        switch self {
        case .home: "All joined rooms and direct messages"
        case .favourites: "Starred rooms and direct messages"
        case .people: "Direct messages"
        case .outside: "Rooms outside your joined Spaces, excluding direct messages"
        }
    }

    var label: String { self == .outside ? "Outside" : scope.title }
}

/// Built-in lists are local views of the same rooms. Only a Matrix Space has a room ID.
enum RoomScope: Equatable {
    case home, favourites, people, outside
    case space(String)

    var title: String {
        switch self {
        case .home: "Home"
        case .favourites: "Favourites"
        case .people: "People"
        case .outside: "Rooms outside of a Space"
        case .space: "Space"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .favourites: "star.fill"
        case .people: "person.2.fill"
        case .outside: "rectangle.stack.badge.minus"
        case .space: "square.stack.3d.up"
        }
    }

    var emptyTitle: String {
        switch self {
        case .home: "No joined rooms yet"
        case .favourites: "No favourites yet"
        case .people: "No direct messages yet"
        case .outside: "No rooms outside of a Space"
        case .space: "No joined rooms in this Space"
        }
    }

    var emptyHint: String {
        switch self {
        case .home: "Rooms appear here as your account syncs."
        case .favourites: "Click the star in a room or direct message to add it here."
        case .people: "Use the plus beside Direct messages to start a conversation."
        case .outside: "Rooms without a Space appear here. Direct messages are in People."
        case .space: "Rooms you join in this Space appear here."
        }
    }

    var usesFolders: Bool {
        switch self {
        case .home, .space: true
        case .favourites, .people, .outside: false
        }
    }
}
