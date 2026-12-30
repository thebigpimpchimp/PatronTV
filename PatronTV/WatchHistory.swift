import Foundation
import Observation

/// Resume positions, stored on this Apple TV.
@MainActor
@Observable
final class WatchHistory {
    struct Entry: Codable {
        let post: Post
        let position: Double
        let duration: Double
        let updatedAt: Date

        var fraction: Double { min(max(position / duration, 0), 1) }
        var isFinished: Bool { fraction > 0.95 }
        var remaining: Double { max(duration - position, 0) }
    }

    private static let key = "watchHistory"
    /// tvOS caps UserDefaults at about 500 KB, so keep only the most recent entries.
    private static let limit = 100

    private(set) var entries: [String: Entry] = [:]

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = saved
        }
    }

    var continueWatching: [Post] {
        entries.values
            .filter { !$0.isFinished }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(12)
            .map(\.post)
    }

    func resumePosition(for post: Post) -> Double? {
        guard let entry = entries[post.id], !entry.isFinished else { return nil }
        return entry.position
    }

    func record(_ post: Post, position: Double, duration: Double) {
        guard duration.isFinite, duration > 0, position.isFinite, position > 10 else { return }
        entries[post.id] = Entry(post: post, position: position, duration: duration, updatedAt: .now)
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.updatedAt < $1.value.updatedAt }) {
            entries[oldest.key] = nil
        }
        save()
    }

    func clear() {
        entries = [:]
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
