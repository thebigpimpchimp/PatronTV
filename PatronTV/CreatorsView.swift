import SwiftUI

struct CreatorsView: View {
    let api: PatreonAPI

    @State private var creators: [Creator]?
    @State private var errorMessage: String?

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: 40, alignment: .top),
        count: 5
    )

    var body: some View {
        Group {
            if let creators {
                if creators.isEmpty {
                    ContentUnavailableView(
                        "No memberships found",
                        systemImage: "person.2.slash",
                        description: Text("Creators you follow on this Patreon account will show up here.")
                    )
                } else {
                    grid(creators)
                }
            } else if let errorMessage {
                VStack(spacing: 30) {
                    Text(errorMessage)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 1000)
                    Button("Try again") { Task { await load() } }
                }
            } else {
                ProgressView()
            }
        }
        .navigationDestination(for: Creator.self) { creator in
            CreatorView(creator: creator, api: api)
        }
        .task {
            if creators == nil { await load() }
        }
    }

    private func grid(_ creators: [Creator]) -> some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 50) {
                ForEach(creators) { creator in
                    NavigationLink(value: creator) {
                        VStack(spacing: 20) {
                            RemoteImage(url: creator.avatarURL)
                                .frame(width: 180, height: 180)
                                .clipShape(Circle())
                            Text(creator.name)
                                .font(.caption)
                                .bold()
                                .lineLimit(2, reservesSpace: true)
                                .multilineTextAlignment(.center)
                            Text(creator.isFree ? "Free member" : "Member")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.card)
                }
            }
            .padding(.vertical, 40)
        }
        .scrollClipDisabled()
    }

    private func load() async {
        errorMessage = nil
        do {
            creators = try await api.creators()
        } catch is CancellationError {
            // The view went away.
        } catch let error as URLError where error.code == .cancelled {
            // Same, reported by URLSession.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct CreatorView: View {
    let creator: Creator
    @State private var feed: PostFeed

    init(creator: Creator, api: PatreonAPI) {
        self.creator = creator
        _feed = State(initialValue: PostFeed(source: .creator(id: creator.id), api: api))
    }

    var body: some View {
        FeedView(feed: feed, title: creator.name)
    }
}
