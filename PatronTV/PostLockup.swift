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
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityText)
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

    private var subtitle: String {
        let date = post.publishedAt?.formatted(.dateTime.day().month().year())
        return [showsCreator ? post.creatorName : date, post.duration?.lengthText]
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
        return [post.title, subtitle, kind].compactMap { $0 }.joined(separator: ", ")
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

/// The posts of a feed in rows of four, loading more as the end comes into view.
struct PostGrid: View {
    let feed: PostFeed
    var skipsFirst = false
    var showsCreator = true

    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: 40, alignment: .top),
        count: 4
    )

    var body: some View {
        VStack(spacing: 50) {
            LazyVGrid(columns: Self.columns, spacing: 50) {
                ForEach(skipsFirst ? Array(feed.posts.dropFirst()) : feed.posts) { post in
                    PostLockup(post: post, showsCreator: showsCreator)
                        .onAppear {
                            if post.id == feed.posts.last?.id {
                                Task { await feed.loadMore() }
                            }
                        }
                }
            }
            if let message = feed.errorMessage {
                Text(message)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Try Again") { Task { await feed.loadMore() } }
            } else if feed.isLoading {
                ProgressView()
            } else if !feed.reachedEnd {
                Button("Show More") { Task { await feed.loadMore() } }
            }
        }
        .frame(maxWidth: .infinity)
        .focusSection()
    }
}
