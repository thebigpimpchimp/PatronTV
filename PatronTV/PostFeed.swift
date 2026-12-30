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

    /// How many posts it has looked at so far, while it's still putting them in order.
    private(set) var gathered = 0

    private let source: FeedSource
    private let order: PostOrder
    /// Everything loaded so far, when the posts have to be sorted here instead of by Patreon.
    private var unsorted: [Post]?
    private let api: PatreonAPI
    private var cursor: String?
    private var loadedAt: Date?
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(source: FeedSource, api: PatreonAPI) {
        self.source = source
        self.api = api
        order = .newest
    }

    /// Patreon can sort by date. For length, this has to load everything first.
    init(creator: Creator, order: PostOrder, api: PatreonAPI) {
        source = .creator(id: creator.id, oldestFirst: order == .oldest)
        self.api = api
        self.order = order
        if order == .longest || order == .shortest { unsorted = [] }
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
        let task = Task { [weak self] in
            await self?.fetchMore()
            // Lets go of the feed between pages, so leaving the screen stops the loading.
            while await self?.gatherPage() == true {}
        }
        loading = task
        await task.value
        loading = nil
    }

    /// Text and image posts are skipped, so a page can come back with little or nothing to play.
    /// Keep going until there are two new rows, but stop after a few pages.
    private func fetchMore() async {
        guard !isLoading, !reachedEnd, unsorted == nil else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let target = posts.count + 8
        do {
            for _ in 0..<5 {
                let page = try await api.posts(from: source, cursor: cursor)
                if order == .oldest, cursor == nil, Self.isNewestFirst(page.posts) {
                    // Patreon ignored the order, so sort them here.
                    unsorted = []
                    return
                }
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

    /// Loads one more page of a list that's sorted here. Returns whether there's more to do.
    private func gatherPage() async -> Bool {
        guard let sofar = unsorted, !reachedEnd else { return false }
        isLoading = true
        errorMessage = nil
        do {
            let page = try await api.posts(from: source, cursor: cursor)
            let known = Set(sofar.map(\.id))
            let all = sofar + page.posts.filter { !known.contains($0.id) }
            unsorted = all
            gathered = all.count
            loadedAt = .now
            if let next = page.nextCursor, next != cursor {
                cursor = next
                return true
            }
            posts = sorted(all)
            reachedEnd = true
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
        return false
    }

    /// Posts without a length go last either way.
    private func sorted(_ posts: [Post]) -> [Post] {
        switch order {
        case .newest: posts.sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        case .oldest: posts.sorted { ($0.publishedAt ?? .distantFuture) < ($1.publishedAt ?? .distantFuture) }
        case .longest: posts.sorted { ($0.duration ?? -1) > ($1.duration ?? -1) }
        case .shortest: posts.sorted { ($0.duration ?? .infinity) < ($1.duration ?? .infinity) }
        }
    }

    private static func isNewestFirst(_ posts: [Post]) -> Bool {
        guard let first = posts.first?.publishedAt, let last = posts.last?.publishedAt else { return false }
        return first > last
    }
}
