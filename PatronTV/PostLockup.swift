import SwiftUI

/// A post in the standard tvOS arrangement: artwork that lifts when it's selected, with text below.
struct PostLockup: View {
    let post: Post
    var showsCreator = true

    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.openedPost = post
        } label: {
            artwork
                .hoverEffect(.highlight)
            Text(post.title)
                .font(.caption)
                .fontWeight(.semibold)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                if showsCreator, let creator = post.creatorName { Text(creator) }
                Text(dateAndLength)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityText)
        .contextMenu {
            Button(
                model.library.isSaved(post) ? "Remove from Watch Later" : "Save to Watch Later",
                systemImage: model.library.isSaved(post) ? "bookmark.slash" : "bookmark"
            ) { model.library.toggleSaved(post) }
            if let creator = post.creator, !model.library.isHidden(creatorID: creator.id) {
                Button("Hide \(creator.name)", systemImage: "eye.slash") {
                    model.library.setHidden(true, creatorID: creator.id)
                }
            }
        }
    }

    private var artwork: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { RemoteImage(url: post.thumbnailURL) }
            .overlay(alignment: .bottom) {
                if let entry = model.history.entries[post.id] {
                    WatchProgress(entry: entry)
                }
            }
            .overlay(alignment: .topLeading) {
                if model.library.isSaved(post) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(12)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.6), in: Circle())
                        .padding(12)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Ordinary videos need no mark. The rest show how they'll open.
    private var symbol: String? {
        switch post.media {
        case .video: nil
        case .audio: "waveform"
        case .youTube: "arrow.up.forward"
        case .external: "qrcode"
        }
    }

    private var dateAndLength: String {
        [post.publishedAt?.formatted(.dateTime.day().month().year()), post.duration?.lengthText]
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    private var accessibilityText: String {
        let kind: String? = switch post.media {
        case .video: nil
        case .audio: "Audio"
        case .youTube: "Opens in YouTube"
        case .external: "Watch on your phone"
        }
        return [post.title, showsCreator ? post.creatorName : nil, dateAndLength, kind].compactMap { $0 }.joined(separator: ", ")
    }
}

private struct WatchProgress: View {
    let entry: WatchHistory.Entry

    var body: some View {
        HStack(spacing: 12) {
            if entry.isFinished {
                Image(systemName: "checkmark")
                Text("Watched")
                Spacer()
            } else {
                Image(systemName: "play.fill")
                Capsule()
                    .fill(.white.opacity(0.35))
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            Capsule()
                                .fill(.white)
                                .frame(width: max(proxy.size.width * entry.fraction, 6))
                        }
                    }
                    .frame(height: 6)
                Text(entry.remaining.lengthText)
            }
        }
        .font(.system(size: 21, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
        .padding(.top, 48)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
    }
}

/// Posts in rows of four.
struct PostRows: View {
    let posts: [Post]
    var showsCreator = true
    var onReachEnd: () -> Void = {}

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: 40, alignment: .top),
        count: 4
    )

    var body: some View {
        LazyVGrid(columns: Self.columns, spacing: 50) {
            ForEach(posts) { post in
                PostLockup(post: post, showsCreator: showsCreator)
                    .onAppear { if post.id == posts.last?.id { onReachEnd() } }
            }
        }
        .focusSection()
    }
}

/// A feed's posts, loading more as the end comes into view.
struct PostGrid: View {
    let feed: PostFeed
    /// The posts to show, once the filters have been applied.
    let posts: [Post]
    var showsCreator = true
    /// Filters can hide whole pages, so this keeps loading until there are enough to show.
    @State private var wanted = 8

    private struct Progress: Equatable { let loaded: Int, wanted: Int }

    var body: some View {
        VStack(spacing: 50) {
            PostRows(posts: posts, showsCreator: showsCreator) { wanted = posts.count + 8 }
            if let message = feed.errorMessage {
                Text(message)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try Again") { Task { await feed.loadMore() } }
            } else if feed.isLoading {
                ProgressView()
                if feed.gathered > 0 {
                    Text("Sorting \(feed.gathered) posts so far").foregroundStyle(.secondary)
                }
            } else if !feed.reachedEnd {
                Button("Show More") { Task { await feed.loadMore() } }
            }
        }
        .frame(maxWidth: .infinity)
        .focusSection()
        .task(id: Progress(loaded: feed.posts.count, wanted: wanted)) {
            if posts.count < wanted, feed.errorMessage == nil { await feed.loadMore() }
        }
    }
}
