import Foundation
import Observation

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
    @ObservationIgnored private var loading: Task<Void, Never>?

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

    /// Fetches the newest posts, keeping what's on screen until they arrive.
    func refresh() async {
        guard !isLoading, let page = try? await api.posts(from: source, cursor: nil), !page.posts.isEmpty else { return }
        posts = page.posts
        cursor = page.nextCursor
        reachedEnd = page.nextCursor == nil
        loadedAt = .now
    }

    /// Loads the next posts. The work belongs to the feed, not to the view that asked for it: tvOS can
    /// build a screen twice, and cancelling the first view's request would leave the second with nothing.
    func loadMore() async {
        if let loading { return await loading.value }
        let task = Task { await fetchMore() }
        loading = task
        await task.value
        loading = nil
    }

    /// Text and image posts are skipped, so a page can come back with little or nothing to play.
    /// Keep going until there are two new rows, but stop after a few pages.
    private func fetchMore() async {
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
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
