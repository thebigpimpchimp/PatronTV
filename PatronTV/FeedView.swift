import Observation
import SwiftUI

/// One scrolling list of playable posts: either everyone you follow, or a single creator.
@MainActor
@Observable
final class PostFeed {
    private(set) var posts: [Post] = []
    private(set) var isLoading = false
    private(set) var reachedEnd = false
    private(set) var errorMessage: String?

    private let source: FeedSource
    private let api: PatreonAPI
    private var cursor: String?
    private var loadedAt: Date?

    init(source: FeedSource, api: PatreonAPI) {
        self.source = source
        self.api = api
    }

    var isStale: Bool {
        guard let loadedAt else { return false }
        return Date.now.timeIntervalSince(loadedAt) > 30 * 60
    }

    func loadIfNeeded() async {
        if posts.isEmpty { await loadMore() }
    }

    func reload() async {
        guard !isLoading else { return }
        posts = []
        cursor = nil
        reachedEnd = false
        await loadMore()
    }

    /// Text and image posts are skipped, so a page can come back with little or nothing to play.
    /// Keep going until there are two new rows, but stop after a few pages.
    func loadMore() async {
        guard !isLoading, !reachedEnd else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let target = posts.count + 8
        do {
            for _ in 0..<5 {
                let page = try await api.posts(from: source, cursor: cursor)
                let known = Set(posts.map(\.id))
                posts += page.posts.filter { !known.contains($0.id) }
                loadedAt = .now

                guard let next = page.nextCursor, next != cursor else {
                    reachedEnd = true
                    return
                }
                cursor = next
                if posts.count >= target { return }
            }
        } catch is CancellationError {
            // The view went away.
        } catch let error as URLError where error.code == .cancelled {
            // Same, reported by URLSession.
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct FeedView: View {
    let feed: PostFeed
    var title: String?
    var showsContinueWatching = false

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: 40, alignment: .top),
        count: 4
    )

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                if let title {
                    Text(title).font(.title2).bold()
                }
                if showsContinueWatching, !model.history.continueWatching.isEmpty {
                    continueWatching
                    Text("Latest").font(.headline)
                }
                LazyVGrid(columns: Self.columns, spacing: 50) {
                    ForEach(feed.posts) { post in
                        PostCard(post: post, showsCreator: title == nil)
                            .onAppear {
                                if post.id == feed.posts.last?.id {
                                    Task { await feed.loadMore() }
                                }
                            }
                    }
                }
                .focusSection()

                footer
                    .frame(maxWidth: .infinity)
                    .focusSection()
            }
            .padding(.vertical, 40)
        }
        .scrollClipDisabled()
        .task { await feed.loadIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, feed.isStale {
                Task { await feed.reload() }
            }
        }
    }

    private var continueWatching: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Continue watching").font(.headline)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(model.history.continueWatching) { post in
                        PostCard(post: post)
                            .containerRelativeFrame(.horizontal, count: 4, spacing: 40)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .focusSection()
    }

    @ViewBuilder
    private var footer: some View {
        if let message = feed.errorMessage {
            VStack(spacing: 30) {
                Text(message)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1000)
                Button("Try again") { Task { await feed.loadMore() } }
            }
        } else if feed.reachedEnd {
            if feed.posts.isEmpty {
                ContentUnavailableView(
                    "Nothing to play yet",
                    systemImage: "play.slash",
                    description: Text("Videos and audio that your memberships unlock will show up here.")
                )
            }
        } else if feed.posts.isEmpty, feed.isLoading {
            ProgressView()
        } else {
            Button {
                Task { await feed.loadMore() }
            } label: {
                if feed.isLoading { ProgressView() } else { Text("Show more") }
            }
        }
    }
}

struct PostCard: View {
    let post: Post
    var showsCreator = true

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.openedPost = post
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { RemoteImage(url: post.thumbnailURL) }
                    .clipped()
                    .overlay(alignment: .bottomTrailing) { badge }
                    .overlay(alignment: .bottom) { progressBar }

                VStack(alignment: .leading, spacing: 8) {
                    Text(post.title)
                        .font(.caption)
                        .bold()
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.card)
    }

    private var subtitle: String {
        let date = post.publishedAt?.formatted(date: .abbreviated, time: .omitted)
        return [showsCreator ? post.creatorName : nil, date].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    private var badge: some View {
        if let badge = badgeContent {
            HStack(spacing: 8) {
                if let symbol = badge.symbol { Image(systemName: symbol) }
                Text(badge.text)
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
            .padding(14)
        }
    }

    private var badgeContent: (text: String, symbol: String?)? {
        let length = post.duration.map { Self.format($0) }
        switch post.media {
        case .video:
            guard let length else { return nil }
            return (length, nil)
        case .audio: return (length ?? "Audio", "waveform")
        case .youTube: return ("YouTube", "arrow.up.forward.app")
        case .external: return ("On phone", "qrcode")
        }
    }

    @ViewBuilder
    private var progressBar: some View {
        if let entry = model.history.entries[post.id] {
            GeometryReader { proxy in
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: proxy.size.width * (entry.isFinished ? 1 : entry.fraction))
            }
            .frame(height: 8)
            .background(Color.black.opacity(0.5))
            .accessibilityLabel(entry.isFinished ? "Watched" : "\(Int(entry.fraction * 100)) percent watched")
        }
    }

    private static func format(_ seconds: Double) -> String {
        let duration = Duration.seconds(seconds)
        return seconds >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }
}
