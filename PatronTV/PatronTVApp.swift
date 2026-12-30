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

        Group {
            if let api = model.api {
                LibraryView(api: api)
                    .id(api.sessionID)
            } else {
                SignInView()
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
    let api: PatreonAPI
    @State private var latest: PostFeed

    init(api: PatreonAPI) {
        self.api = api
        _latest = State(initialValue: PostFeed(source: .latest, api: api))
    }

    var body: some View {
        TabView {
            FeedView(feed: latest, showsContinueWatching: true)
                .tabItem { Label("Latest", systemImage: "play.rectangle") }

            NavigationStack {
                CreatorsView(api: api)
            }
            .tabItem { Label("Creators", systemImage: "person.2") }

            AccountView()
                .tabItem { Label("Account", systemImage: "gearshape") }
        }
    }
}
