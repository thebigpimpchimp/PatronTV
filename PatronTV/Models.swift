import Foundation

struct PatreonAccount {
    let name: String
    let cookies: PatreonCookies
}

struct Creator: Identifiable, Hashable {
    let id: String
    let name: String
    let avatarURL: URL?
    let isFree: Bool
}

struct Post: Identifiable, Hashable, Codable {
    enum Media: Hashable, Codable {
        /// Hosted by Patreon, plays in the app.
        case video
        case audio
        /// Hosted on YouTube, opens in the YouTube app.
        case youTube(id: String)
        /// Hosted somewhere tvOS can't play, such as a Vimeo embed.
        case external(provider: String)
    }

    let id: String
    let title: String
    let creatorID: String?
    let creatorName: String?
    let publishedAt: Date?
    let thumbnailURL: URL?
    let duration: Double?
    let media: Media

    var creator: Creator? {
        guard let creatorID, let creatorName else { return nil }
        return Creator(id: creatorID, name: creatorName, avatarURL: nil, isFree: false)
    }

    var webURL: URL { URL(string: "https://www.patreon.com/posts/\(id)")! }
}

struct PostPage {
    let posts: [Post]
    let nextCursor: String?
}

enum FeedSource: Hashable {
    case latest
    case creator(id: String, oldestFirst: Bool)
    case search(creatorID: String, words: String)
}

enum PatreonError: LocalizedError {
    case signedOut
    case blocked
    case server(status: Int, detail: String?)
    case unreadable
    case nothingPlayable

    var errorDescription: String? {
        switch self {
        case .signedOut:
            "You’ve been signed out of Patreon."
        case .blocked:
            "Patreon’s bot protection turned this request away. Wait a few minutes, then try again."
        case .server(let status, let detail):
            "Patreon returned an error (\(status)). \(detail ?? "Try again in a moment.")"
        case .unreadable:
            "Patreon’s reply wasn’t in the format this app expects. The API may have changed."
        case .nothingPlayable:
            "Patreon didn’t return a video or audio stream for this post."
        }
    }
}
