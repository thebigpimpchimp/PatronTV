import SwiftUI

@main
struct PatronTVApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

/// Shows sign-in or the library, and presents whichever post is opened from anywhere in the app.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        ZStack {
            if let api = model.api {
                LibraryView(api: api)
            } else if let flow = model.signIn {
                SignInView(flow: flow)
            }
        }
        .fullScreenCover(item: $model.openedPost) { post in
            PostScreen(post: post)
        }
        .task {
            await model.refreshAccount()
        }
    }
}

struct LibraryView: View {
    private enum Section: String {
        case home, search, creators, watchLater, settings
    }

    let api: PatreonAPI
    @State private var section = Section.home
    @State private var latest: PostFeed

    init(api: PatreonAPI) {
        self.api = api
        _latest = State(initialValue: PostFeed(source: .latest, api: api))
    }

    /// Waits for the first posts, so the app opens on them rather than on the menu.
    private var isReady: Bool {
        !latest.posts.isEmpty || latest.reachedEnd || latest.errorMessage != nil
    }

    var body: some View {
        ZStack {
            if isReady {
                tabs
            } else {
                Backdrop()
                ProgressView()
            }
        }
        .task { await latest.loadIfNeeded() }
    }

    private var tabs: some View {
        TabView(selection: $section) {
            Tab("Home", systemImage: "house", value: .home) {
                HomeView(feed: latest, api: api)
            }
            Tab("Search", systemImage: "magnifyingglass", value: .search) {
                SearchView(api: api)
            }
            Tab("Creators", systemImage: "person.2", value: .creators) {
                CreatorsView(api: api)
            }
            Tab("Watch Later", systemImage: "bookmark", value: .watchLater) {
                WatchLaterView(api: api)
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(api: api)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .background { MenuArrowHider() }
    }
}
