import SwiftUI

/// Finds creators anywhere on Patreon, and videos from the creators you follow.
struct SearchView: View {
    let api: PatreonAPI

    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var creators: [Creator] = []
    @State private var posts: [Post] = []
    @State private var isSearching = false
    @State private var searchedFor = ""
    @State private var errorMessage: String?

    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 50) {
                    if !creators.isEmpty {
                        VStack(alignment: .leading, spacing: 26) {
                            Text("Creators on Patreon").font(.headline)
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: 50) {
                                    ForEach(creators) { creator in
                                        CreatorLockup(creator: creator, showsMembership: false)
                                            .containerRelativeFrame(.horizontal, count: 6, spacing: 50)
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                            .scrollClipDisabled()
                        }
                        .focusSection()
                    }
                    if !posts.isEmpty {
                        VStack(alignment: .leading, spacing: 26) {
                            Text("From Creators You Follow").font(.headline)
                            PostRows(posts: posts)
                        }
                    }
                    status
                }
                .padding(.vertical, 40)
            }
            .scrollClipDisabled()
            .searchable(text: $query, prompt: "Creators and videos")
            .background { Backdrop() }
            .navigationDestination(for: Creator.self) { CreatorView(creator: $0, api: api) }
        }
        // Keeps the words being typed clear of the menu label.
        .padding(.top, 60)
        .background { Backdrop() }
        .task(id: words) { await search() }
        #if DEBUG
        .onAppear { query = ProcessInfo.processInfo.environment["PATRONTV_QUERY"] ?? query }
        #endif
    }

    @ViewBuilder
    private var status: some View {
        if isSearching {
            ProgressView().frame(maxWidth: .infinity)
        } else if creators.isEmpty, posts.isEmpty, !searchedFor.isEmpty {
            Text(errorMessage ?? "Nothing found for “\(searchedFor)”.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func search() async {
        let words = words
        guard words != searchedFor else { return }
        guard words.count >= 2 else {
            creators = []
            posts = []
            searchedFor = ""
            isSearching = false
            errorMessage = nil
            return
        }
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled else { return }
        isSearching = true
        async let foundPosts = api.searchFollowed(for: words, hiding: model.library.hiddenCreatorIDs)
        var problem: String?
        var foundCreators: [Creator] = []
        do { foundCreators = try await api.searchCreators(for: words) } catch { problem = error.localizedDescription }
        let matches = await foundPosts
        guard !Task.isCancelled else { return }
        creators = foundCreators
        posts = matches
        searchedFor = words
        isSearching = false
        errorMessage = problem
    }
}

/// Searches one creator's posts.
struct CreatorSearch: Hashable { let creator: Creator }

struct CreatorSearchView: View {
    let creator: Creator
    let api: PatreonAPI
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var feed: PostFeed?

    var body: some View {
        ScrollView {
            VStack {
                if let feed {
                    if feed.posts.isEmpty, feed.reachedEnd {
                        Text("No videos found.").foregroundStyle(.secondary)
                    } else {
                        PostGrid(feed: feed, showsCreator: false)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        }
        .scrollClipDisabled()
        .searchable(text: $query, prompt: "Search \(creator.name)")
        .onAppear { model.isSearchingCreator = true }
        .onDisappear { model.isSearchingCreator = false }
        .background { Backdrop() }
        #if DEBUG
        .onAppear { query = ProcessInfo.processInfo.environment["PATRONTV_QUERY"] ?? query }
        #endif
        .task(id: query) {
            let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard words.count >= 2 else { return feed = nil }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let next = PostFeed(source: .search(creatorID: creator.id, words: words), api: api)
            feed = next
            await next.loadIfNeeded()
        }
    }
}

extension View {
    /// Moves a page stack down while it shows a creator's search page, whose text would sit under the menu label.
    func clearsMenuForCreatorSearch(_ isSearching: Bool) -> some View {
        padding(.top, isSearching ? 60 : 0)
            .background { Backdrop() }
    }
}
