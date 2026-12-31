import SwiftUI

/// The newest post across the top, then what you're part way through, then everything else.
struct HomeView: View {
    let feed: PostFeed
    let api: PatreonAPI

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var isScrolled = false
    @State private var hasOpened = false
    @FocusState private var isPlayFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let featured = posts.first {
                    content(featured)
                } else if let message = feed.errorMessage {
                    StatusView(title: "Can’t Load Your Videos", symbol: "wifi.exclamationmark", message: message, actionTitle: "Try Again") {
                        Task { await feed.loadMore() }
                    }
                } else if feed.reachedEnd, !feed.posts.isEmpty {
                    NothingMatchesView()
                } else if feed.reachedEnd {
                    StatusView(
                        title: "Nothing to Play Yet",
                        symbol: "play.rectangle",
                        message: "When a creator you support posts a video or audio, it’ll show up here."
                    )
                } else {
                    // Everything so far is hidden, so keep looking.
                    ProgressView().task {
                        while !feed.reachedEnd, feed.errorMessage == nil, !Task.isCancelled {
                            await feed.loadMore()
                            try? await Task.sleep(for: .milliseconds(300))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Backdrop() }
            .navigationDestination(for: Creator.self) { creator in
                CreatorView(creator: creator, api: api)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, feed.isStale {
                Task { await feed.refresh() }
            }
        }
    }

    private var posts: [Post] { model.library.visible(feed.posts) }
    private var continueWatching: [Post] { model.library.visible(model.history.continueWatching) }

    private func content(_ featured: Post) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 60) {
                FeaturedPost(post: featured, isPlayFocused: $isPlayFocused)
                    .containerRelativeFrame(.vertical, alignment: .bottomLeading) { height, _ in height * 0.68 }
                    .focusSection()
                    .onScrollVisibilityChange(threshold: 0.6) { isVisible in
                        withAnimation(.easeInOut(duration: 0.4)) { isScrolled = !isVisible }
                    }

                if !continueWatching.isEmpty {
                    VStack(alignment: .leading, spacing: 26) {
                        Text("Continue Watching").font(.headline)
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 40) {
                                ForEach(continueWatching) { post in
                                    PostLockup(post: post)
                                        .containerRelativeFrame(.horizontal, count: 4, spacing: 40)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .scrollClipDisabled()
                    }
                    .focusSection()
                }

                VStack(alignment: .leading, spacing: 26) {
                    HStack {
                        Text("Latest").font(.headline)
                        Spacer()
                        FilterMenu()
                    }
                    .focusSection()
                    PostGrid(feed: feed, posts: Array(posts.dropFirst()))
                }
            }
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .background {
            FeaturedArtwork(url: featured.thumbnailURL, isScrolled: isScrolled)
        }
        // From further down, Menu goes back to the top. From the top, tvOS moves to the menu bar.
        .onExitCommand(perform: isScrolled ? { isPlayFocused = true } : nil)
        .task {
            // Open with Play selected rather than the menu, but only the first time.
            guard !hasOpened else { return }
            hasOpened = true
            isPlayFocused = true
        }
    }
}

private struct FeaturedPost: View {
    let post: Post
    var isPlayFocused: FocusState<Bool>.Binding
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(post.title)
                .font(.title)
                .fontWeight(.bold)
                .lineLimit(2)
                .frame(maxWidth: 1150, alignment: .leading)
            Text(details)
                .foregroundStyle(.white.opacity(0.8))
            HStack(spacing: 30) {
                Button {
                    model.openedPost = post
                } label: {
                    Label(actionTitle, systemImage: actionSymbol)
                }
                .focused(isPlayFocused)
                if let creator = post.creator {
                    NavigationLink("More from \(creator.name)", value: creator)
                }
                Button(
                    model.library.isSaved(post) ? "Saved" : "Watch Later",
                    systemImage: model.library.isSaved(post) ? "bookmark.fill" : "bookmark"
                ) { model.library.toggleSaved(post) }
            }
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .shadow(color: .black.opacity(0.35), radius: 12)
    }

    private var details: String {
        [post.creatorName, post.publishedAt?.formatted(date: .long, time: .omitted), post.duration?.lengthText]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private var actionTitle: String {
        switch post.media {
        case .video, .audio: model.history.resumePosition(for: post) == nil ? "Play" : "Resume"
        case .youTube: "Watch on YouTube"
        case .external: "Watch on Your Phone"
        }
    }

    private var actionSymbol: String {
        switch post.media {
        case .video, .audio: "play.fill"
        case .youTube: "arrow.up.forward"
        case .external: "qrcode"
        }
    }
}

/// Fills the screen behind the featured post, then softens as the rows scroll up over it.
private struct FeaturedArtwork: View {
    let url: URL?
    let isScrolled: Bool

    var body: some View {
        RemoteImage(url: url, maxPixels: 1920)
            .blur(radius: isScrolled ? 60 : 0, opaque: true)
            .overlay {
                LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.1), .clear], startPoint: .leading, endPoint: .trailing)
            }
            .overlay {
                LinearGradient(
                    stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.92), location: 0.86)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .overlay { Color.black.opacity(isScrolled ? 0.6 : 0) }
            .ignoresSafeArea()
    }
}
