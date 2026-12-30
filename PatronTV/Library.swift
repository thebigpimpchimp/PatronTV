import CoreGraphics
import Foundation
import Observation

enum VideoQuality: String, CaseIterable, Identifiable {
    case automatic, p1080, p720, p480

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }

    /// The largest picture to stream. Zero means no limit.
    var maximumSize: CGSize {
        switch self {
        case .automatic: .zero
        case .p1080: CGSize(width: 1920, height: 1080)
        case .p720: CGSize(width: 1280, height: 720)
        case .p480: CGSize(width: 854, height: 480)
        }
    }
}

/// The choices someone makes about their library: saved videos, hidden creators and picture quality.
@MainActor
@Observable
final class Library {
    private static let savedKey = "watchLater", hiddenKey = "hiddenCreators", qualityKey = "videoQuality"
    /// tvOS limits how much an app can keep, so the oldest saved videos make way after this many.
    private static let limit = 150

    private(set) var saved: [Post] = []
    private(set) var hiddenCreatorIDs: Set<String> = []
    var quality: VideoQuality {
        didSet { UserDefaults.standard.set(quality.rawValue, forKey: Self.qualityKey) }
    }

    init() {
        let store = UserDefaults.standard
        quality = store.string(forKey: Self.qualityKey).flatMap(VideoQuality.init) ?? .automatic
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

    func visible(_ posts: [Post]) -> [Post] { posts.filter { !isHidden(creatorID: $0.creatorID) } }

    func clear() {
        saved = []
        hiddenCreatorIDs = []
        storeSaved()
        UserDefaults.standard.removeObject(forKey: Self.hiddenKey)
    }

    private func storeSaved() {
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: Self.savedKey)
    }
}
