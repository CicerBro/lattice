import SwiftUI
import LatticeKit

struct JoinedSpaces: View {
    let chat: Chat
    let discover: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var refresh = 0
    @ViewState private var status = Status.checking

    private enum Status {
        case checking, incomplete, unavailable
        case checked(Set<String>)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Joined Spaces").font(.headline)
                Spacer()
                if case .checking = status { ProgressView().controlSize(.small) }
                Button { refresh += 1 } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh Spaces").accessibilityLabel("Refresh Spaces")
            }
            membershipStatus
                .frame(maxWidth: .infinity, minHeight: chat.spaces.isEmpty ? 144 : 0)
            if !chat.spaces.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(chat.spaces) { space in
                            HStack(spacing: 12) {
                                Avatar(pictures: chat.pictures, url: chat.preview ? space.id : space.avatar,
                                       title: space.title, size: 36, round: false)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(space.title).fontWeight(.medium).lineLimit(1)
                                    let parents = chat.graph.parents(of: space.id)
                                    if !parents.isEmpty {
                                        Text(parents.map(\.title).joined(separator: ", "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                                Button("Open") {
                                    chat.chooseSpace(space.id)
                                    dismiss()
                                }.accessibilityLabel("Open \(space.title)")
                            }
                            .frame(height: 44)
                        }
                    }.padding(.trailing, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(5, chat.spaces.count)) * 48)
            }
            Divider()
            Button("Browse public Spaces", systemImage: "magnifyingglass", action: discover)
        }
        .task(id: refresh) {
            if chat.preview { status = .checked(Set(chat.spaces.map(\.id))); return }
            guard let account = chat.account else { status = .unavailable; return }
            status = .checking
            do {
                let ids = try await account.joinedSpaceIDs()
                guard !Task.isCancelled, chat.account === account else { return }
                chat.directory?.refreshSpaces()
                status = ids.map(Status.checked) ?? .incomplete
            } catch {
                if !Task.isCancelled { status = .unavailable }
            }
        }
    }

    @ViewBuilder private var membershipStatus: some View {
        switch status {
        case .checking:
            if chat.spaces.isEmpty { Text("Checking Space membership…").foregroundStyle(.secondary) }
        case .unavailable:
            Label("Couldn’t check your Spaces with the homeserver. Refresh to try again.",
                  systemImage: "exclamationmark.triangle")
        case .checked(let ids) where ids == Set(chat.spaces.map(\.id)):
            if ids.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up").font(.largeTitle).foregroundStyle(Ink.accent)
                    Text("You haven’t joined any Spaces").font(.headline)
                    Text("Spaces group related rooms. You can join a room without joining a Space.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .frame(maxWidth: 340).fixedSize(horizontal: false, vertical: true)
                }
            }
        case .checked, .incomplete:
            Label("Some memberships haven’t synced yet. Refresh once sync finishes.",
                  systemImage: "arrow.triangle.2.circlepath")
        }
    }
}
