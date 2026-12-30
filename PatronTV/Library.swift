import Foundation
import Observation

/// The choices someone makes about their library: saved videos, hidden creators, filters and picture quality.
@MainActor
@Observable
final class Library {
    private static let savedKey = "watchLater", hiddenKey = "hiddenCreators", qualityKey = "videoQuality",
                       filterKey = "postFilter", ordersKey = "creatorOrders"
    /// tvOS limits how much an app can keep, so the oldest saved videos make way after this many.
    private static let limit = 150

    private(set) var saved: [Post] = []
    private(set) var hiddenCreatorIDs: Set<String> = []
    var quality: VideoQuality {
        didSet { UserDefaults.standard.set(quality.height ?? 0, forKey: Self.qualityKey) }
    }
    var filter = PostFilter() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(filter), forKey: Self.filterKey) }
    }
    /// The order chosen for each creator, by creator ID.
    private var orders: [String: String] = [:]

    init() {
        let store = UserDefaults.standard
        // Version 1.2 kept this as text, such as "p1080".
        let height = store.string(forKey: Self.qualityKey).flatMap { Int($0.filter(\.isNumber)) } ?? 0
        quality = VideoQuality(height: height > 0 ? height : nil)
        if let data = store.data(forKey: Self.filterKey), let saved = try? JSONDecoder().decode(PostFilter.self, from: data) {
            filter = saved
        }
        orders = store.dictionary(forKey: Self.ordersKey) as? [String: String] ?? [:]
        hiddenCreatorIDs = Set(store.stringArray(forKey: Self.hiddenKey) ?? [])
        if let data = store.data(forKey: Self.savedKey), let posts = try? JSONDecoder().decode([Post].self, from: data) {
            saved = posts
        }
    }

    func isSaved(_ post: Post) -> Bool { saved.contains { $0.id == post.id } }

    func toggleSaved(_ post: Post) {
        if isSaved(post) {
            saved.removeAll { $0.id == post.id }
        } else {
            saved = Array(([post] + saved).prefix(Self.limit))
        }
        storeSaved()
    }

    /// Picture links expire, so saved videos pick up fresh details now and then.
    func update(_ post: Post) {
        guard let index = saved.firstIndex(where: { $0.id == post.id }), saved[index] != post else { return }
        saved[index] = post
        storeSaved()
    }

    func isHidden(creatorID: String?) -> Bool { creatorID.map(hiddenCreatorIDs.contains) ?? false }

    func setHidden(_ isHidden: Bool, creatorID: String) {
        if isHidden { hiddenCreatorIDs.insert(creatorID) } else { hiddenCreatorIDs.remove(creatorID) }
        UserDefaults.standard.set(Array(hiddenCreatorIDs), forKey: Self.hiddenKey)
    }

    func order(forCreator id: String) -> PostOrder { orders[id].flatMap(PostOrder.init) ?? .newest }

    func setOrder(_ order: PostOrder, forCreator id: String) {
        orders[id] = order == .newest ? nil : order.rawValue
        UserDefaults.standard.set(orders, forKey: Self.ordersKey)
    }

    /// Leaves out hidden creators as well as anything the filter hides.
    func visible(_ posts: [Post]) -> [Post] { posts.filter { !isHidden(creatorID: $0.creatorID) && filter.matches($0) } }

    func clear() {
        saved = []
        hiddenCreatorIDs = []
        filter = PostFilter()
        orders = [:]
        storeSaved()
        UserDefaults.standard.removeObject(forKey: Self.ordersKey)
        UserDefaults.standard.removeObject(forKey: Self.hiddenKey)
    }

    private func storeSaved() {
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.savedKey)
    }
}
