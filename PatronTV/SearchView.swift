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
                    let posts = posts.filter(model.library.filter.matches)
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
        } else if case let hidden = posts.count - posts.filter(model.library.filter.matches).count, hidden > 0 {
            Text("Your filters hide \(hidden) more.")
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

    // Not .searchable: on a page like this one, its text would sit under the menu.
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                TextField("Search \(creator.name)", text: $query)
                    .submitLabel(.search)
                    .frame(maxWidth: 1000)
                    .focusSection()
                if let feed {
                    let posts = feed.posts.filter(model.library.filter.matches)
                    if feed.posts.isEmpty, feed.reachedEnd {
                        Text("No videos found.").foregroundStyle(.secondary)
                    } else if posts.isEmpty, feed.reachedEnd {
                        NothingMatchesView().frame(maxWidth: .infinity)
                    } else {
                        PostGrid(feed: feed, posts: posts, showsCreator: false).id(ObjectIdentifier(feed))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 40)
            .padding(.bottom, 60)
        }
        .scrollClipDisabled()
        .background { Backdrop() }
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
