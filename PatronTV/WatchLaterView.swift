import SwiftUI

struct WatchLaterView: View {
    let api: PatreonAPI
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.library.saved.isEmpty {
                StatusView(
                    title: "Nothing Saved Yet",
                    symbol: "bookmark",
                    message: "Press and hold any video, then choose Save to Watch Later."
                )
            } else {
                ScrollView {
                    PostRows(posts: model.library.saved)
                        .padding(.top, 70)
                        .padding(.bottom, 60)
                }
                .scrollClipDisabled()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop() }
        .task {
            for post in model.library.saved {
                if let fresh = try? await api.post(id: post.id) { model.library.update(fresh) }
                if Task.isCancelled { return }
            }
        }
    }
}
