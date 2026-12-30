import SwiftUI

struct CreatorLockup: View {
    let creator: Creator
    var showsMembership = true
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationLink(value: creator) {
            RemoteImage(url: creator.avatarURL, maxPixels: 500)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(Circle())
                .contentShape(Circle())
                .hoverEffect(.highlight)
            Text(creator.name)
                .font(.caption)
                .fontWeight(.semibold)
                .lineLimit(1)
            if showsMembership {
                Text(creator.isFree ? "Free member" : "Member")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .buttonBorderShape(.circle)
        .contextMenu {
            let isHidden = model.library.isHidden(creatorID: creator.id)
            Button(isHidden ? "Show Creator" : "Hide Creator", systemImage: isHidden ? "eye" : "eye.slash") {
                model.library.setHidden(!isHidden, creatorID: creator.id)
            }
        }
    }
}

struct CreatorsView: View {
    let api: PatreonAPI

    @Environment(AppModel.self) private var model
    @State private var creators: [Creator]?
    @State private var errorMessage: String?

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: 50, alignment: .top),
        count: 6
    )

    var body: some View {
        NavigationStack {
            Group {
                if let creators, creators.isEmpty {
                    StatusView(
                        title: "No Memberships Found",
                        symbol: "person.2",
                        message: "Creators you follow on this Patreon account will show up here."
                    )
                } else if let creators {
                    let visible = creators.filter { !model.library.isHidden(creatorID: $0.id) }
                    if visible.isEmpty {
                        StatusView(title: "Every Creator Is Hidden", symbol: "eye.slash", message: "Choose who to show in Settings.")
                    } else {
                        grid(visible)
                    }
                } else if let errorMessage {
                    StatusView(title: "Can’t Load Your Creators", symbol: "wifi.exclamationmark", message: errorMessage, actionTitle: "Try Again") {
                        Task { await load() }
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Backdrop() }
            .navigationDestination(for: Creator.self) { creator in
                CreatorView(creator: creator, api: api)
            }
        }
        .task {
            if creators == nil { await load() }
        }
    }

    private func grid(_ creators: [Creator]) -> some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 60) {
                ForEach(creators) { creator in
                    CreatorLockup(creator: creator)
                }
            }
            .focusSection()
            .padding(.top, 40)
            .padding(.bottom, 60)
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
    private let api: PatreonAPI
    @Environment(AppModel.self) private var model
    @State private var feed: PostFeed
    @State private var feedOrder = PostOrder.newest

    init(creator: Creator, api: PatreonAPI) {
        self.creator = creator
        self.api = api
        _feed = State(initialValue: PostFeed(creator: creator, order: .newest, api: api))
    }

    private var posts: [Post] { feed.posts.filter(model.library.filter.matches) }

    private var order: Binding<PostOrder> {
        Binding {
            model.library.order(forCreator: creator.id)
        } set: { order in
            model.library.setOrder(order, forCreator: creator.id)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                HStack(spacing: 32) {
                    if let avatar = creator.avatarURL {
                        RemoteImage(url: avatar, maxPixels: 500)
                            .frame(width: 130, height: 130)
                            .clipShape(Circle())
                    }
                    Text(creator.name).font(.title2).fontWeight(.bold)
                    Spacer()
                    NavigationLink(value: CreatorSearch(creator: creator)) {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    FilterMenu(order: order, creatorID: creator.id)
                }
                .focusSection()
                if feed.posts.isEmpty, feed.reachedEnd {
                    StatusView(
                        title: "Nothing to Play Yet",
                        symbol: "play.rectangle",
                        message: "\(creator.name) hasn’t posted any video or audio that your membership includes."
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.top, 160)
                } else if posts.isEmpty, feed.reachedEnd {
                    NothingMatchesView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 160)
                } else {
                    PostGrid(feed: feed, posts: posts, showsCreator: false)
                        .id(ObjectIdentifier(feed))
                }
            }
            .padding(.top, 40)
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .background { backdrop }
        .navigationDestination(for: CreatorSearch.self) { CreatorSearchView(creator: $0.creator, api: api) }
        .task(id: order.wrappedValue) {
            if order.wrappedValue != feedOrder {
                feedOrder = order.wrappedValue
                feed = PostFeed(creator: creator, order: feedOrder, api: api)
            }
            await feed.loadIfNeeded()
        }
    }

    /// The creator's own picture, blurred until only its colours are left.
    private var backdrop: some View {
        Backdrop()
            .overlay {
                if let picture = creator.avatarURL ?? feed.posts.first?.thumbnailURL {
                    RemoteImage(url: picture, maxPixels: 300)
                        .blur(radius: 120, opaque: true)
                        .opacity(0.4)
                        .overlay {
                            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                        }
                }
            }
            .ignoresSafeArea()
    }
}
