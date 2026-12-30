import Foundation

/// Everything that knows about Patreon's private web API is in this file.
/// If Patreon changes something, this is the only place to fix.
struct PatreonAPI {
    let cookies: PatreonCookies

    // MARK: - Signing in

    enum SignInOutcome {
        case signedIn(PatreonAccount)
        case needsCode(String?)
        case needsApproval
        case needsHumanCheck
        case rejected(String)
    }

    /// Signs in the way Patreon's own sign-in form does. The cookies come back even when more is needed,
    /// because Patreon uses them to recognise this Apple TV on the next try.
    func signIn(email: String, password: String, code: String?) async throws -> (outcome: SignInOutcome, cookies: PatreonCookies) {
        var attributes = ["email": email, "password": password]
        if let code { attributes["two_factor_code"] = code }
        let reply = try await send("login", body: [
            "data": ["type": "user", "attributes": attributes, "relationships": [String: String]()] as [String: Any],
        ])
        let cookies = cookies.updated(from: reply.response)

        if (200..<300).contains(reply.response.statusCode), !cookies.sessionID.isEmpty,
           let account = try? await PatreonAPI(cookies: cookies).account() {
            return (.signedIn(account), cookies)
        }
        return (Self.signInProblem(status: reply.response.statusCode, body: reply.body), cookies)
    }

    /// Patreon explains a refused sign-in in words, so this goes by the words.
    private static func signInProblem(status: Int, body: JSON?) -> SignInOutcome {
        guard let body else { return .needsHumanCheck }
        let error = body["errors"].items.first ?? .null
        let words = ["code_name", "title", "detail"].compactMap { error[$0].string }.joined(separator: " ").lowercased()
        func mentions(_ terms: String...) -> Bool { terms.contains { words.contains($0) } }

        if mentions("captcha") { return .needsHumanCheck }
        if mentions("two factor", "two-factor", "twofactor", "2fa", "one-time", "one time", "verification code", "6-digit", "six-digit") {
            return .needsCode(error["detail"].string)
        }
        if mentions("device", "verify your email", "unrecognized", "unrecognised") { return .needsApproval }
        if let detail = error["detail"].string, !detail.isEmpty { return .rejected(detail) }
        return .rejected(status == 401 || status == 403
            ? "Patreon didn’t accept that email and password."
            : "Patreon couldn’t sign you in (\(status)). Try again in a moment.")
    }

    // MARK: - Account and creators

    /// The signed-in account, with any newer session cookie Patreon sent back.
    func account() async throws -> PatreonAccount {
        let reply = try await send("current_user")
        let root = try Self.checked(reply)
        guard root["data"]["id"].string != nil else { throw PatreonError.signedOut }
        return PatreonAccount(
            name: root["data"]["attributes"]["full_name"].string ?? "Patreon member",
            cookies: cookies.updated(from: reply.response)
        )
    }

    func creators() async throws -> [Creator] {
        // The first lists free and paid memberships. The second is an older form that lists paid ones.
        for include in ["active_memberships.campaign", "pledges.campaign"] {
            let root = try await get("current_user", [
                "include": include,
                "fields[campaign]": "name,url,avatar_photo_url,avatar_photo_image_urls",
            ])
            let creators = Self.parseCreators(root)
            if !creators.isEmpty { return creators }
        }
        return []
    }

    private static func parseCreators(_ root: JSON) -> [Creator] {
        let included = root["included"].items

        // Campaign ID to "is this a free membership", so the user's own campaign isn't listed.
        var memberships: [String: Bool] = [:]
        for item in included where ["member", "pledge"].contains(item["type"].string ?? "") {
            if let campaignID = item["relationships"]["campaign"]["data"]["id"].string {
                memberships[campaignID] = item["attributes"]["is_free_member"].bool ?? false
            }
        }

        var seen = Set<String>()
        return included
            .compactMap { item -> Creator? in
                guard item["type"].string == "campaign",
                      let id = item["id"].string,
                      let name = item["attributes"]["name"].string,
                      memberships.isEmpty || memberships[id] != nil,
                      seen.insert(id).inserted
                else { return nil }
                let attributes = item["attributes"]
                return Creator(
                    id: id,
                    name: name,
                    avatarURL: attributes["avatar_photo_image_urls"]["default"].url ?? attributes["avatar_photo_url"].url,
                    isFree: memberships[id] ?? false
                )
            }
            .sorted {
                if $0.isFree != $1.isFree { return !$0.isFree }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    // MARK: - Posts

    private static let postQuery: [String: String] = [
        "include": "campaign,audio,media,attachments_media",
        "fields[campaign]": "name,url",
        "fields[post]": "title,published_at,post_type,post_file,embed,image,thumbnail,thumbnail_url,current_user_can_view,url",
        "fields[media]": "id,image_urls,display,download_url,mimetype,media_type,metadata,file_name,size_bytes",
        "json-api-use-default-includes": "false",
    ]

    func posts(from source: FeedSource, cursor: String?) async throws -> PostPage {
        var query = Self.postQuery
        if let cursor { query["page[cursor]"] = cursor }

        let path: String
        switch source {
        case .latest:
            path = "stream"
            query["filter[is_following]"] = "true"
        case .creator(let id, _), .search(let id, _):
            path = "posts"
            query["filter[campaign_id]"] = id
            query["filter[contains_exclusive_posts]"] = "true"
            query["filter[is_draft]"] = "false"
            query["sort"] = "-published_at"
            if case .creator(_, oldestFirst: true) = source { query["sort"] = "published_at" }
            if case .search(_, let words) = source { query["filter[search_query]"] = words }
        }

        let root = try await get(path, query)
        let included = Self.index(root["included"].items)
        return PostPage(
            posts: root["data"].items.compactMap { Self.parsePost($0, included: included) },
            nextCursor: Self.nextCursor(root)
        )
    }

    func post(id: String) async throws -> Post? {
        let root = try await get("posts/\(id)", Self.postQuery)
        return root["data"].items.first.flatMap { Self.parsePost($0, included: Self.index(root["included"].items)) }
    }

    // MARK: - Search

    func searchCreators(for words: String) async throws -> [Creator] {
        let root = try await get("search", ["q": words, "page[size]": "20"])
        return root["data"].items.compactMap { item in
            let attributes = item["attributes"]
            guard item["type"].string == "campaign-document", let id = item["id"].string,
                  let name = attributes["name"].string ?? attributes["creator_name"].string else { return nil }
            return Creator(
                id: id.hasPrefix("campaign_") ? String(id.dropFirst("campaign_".count)) : id,
                name: name,
                avatarURL: attributes["avatar_photo_url"].url ?? attributes["thumb"].url ?? attributes["image_url"].url,
                isFree: false
            )
        }
    }

    /// Patreon only searches one creator's posts at a time, so this asks about each one and merges the answers.
    func searchFollowed(for words: String, hiding hidden: Set<String>) async -> [Post] {
        guard let creators = try? await creators() else { return [] }
        var waiting: ArraySlice<Creator> = creators.filter { !hidden.contains($0.id) }.prefix(40)
        return await withTaskGroup(of: [Post].self) { group in
            func next() {
                guard let creator = waiting.popFirst() else { return }
                group.addTask {
                    (try? await posts(from: .search(creatorID: creator.id, words: words), cursor: nil))?.posts ?? []
                }
            }
            for _ in 0..<5 { next() }
            var found: [Post] = []
            for await posts in group {
                found += posts
                next()
            }
            return found.sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        }
    }

    /// Stream links are signed and expire, so this asks for a fresh one each time something is played.
    func streamURL(forPost id: String) async throws -> URL {
        let root = try await get("posts/\(id)", Self.postQuery)
        guard let post = root["data"].items.first,
              let file = Self.playableFile(in: post, included: Self.index(root["included"].items))
        else { throw PatreonError.nothingPlayable }
        return file.url
    }

    private static func nextCursor(_ root: JSON) -> String? {
        if let cursor = root["meta"]["pagination"]["cursors"]["next"].string, !cursor.isEmpty {
            return cursor
        }
        guard let link = root["links"]["next"].string else { return nil }
        return URLComponents(string: link)?.queryItems?.first { $0.name == "page[cursor]" }?.value
    }

    /// Looks up included resources by "type/id".
    private static func index(_ included: [JSON]) -> [String: JSON] {
        var result: [String: JSON] = [:]
        for item in included {
            if let type = item["type"].string, let id = item["id"].string {
                result["\(type)/\(id)"] = item
            }
        }
        return result
    }

    /// Returns nil for posts the account can't view, and for posts with nothing to watch or listen to.
    private static func parsePost(_ json: JSON, included: [String: JSON]) -> Post? {
        let attributes = json["attributes"]
        guard json["type"].string == "post",
              let id = json["id"].string,
              attributes["current_user_can_view"].bool != false
        else { return nil }

        let file = playableFile(in: json, included: included)
        guard let media = file?.media ?? embeddedMedia(attributes) else { return nil }

        let campaignID = json["relationships"]["campaign"]["data"]["id"].string ?? ""
        let thumbnails: [URL?] = [
            attributes["thumbnail"]["large"].url,
            attributes["thumbnail"]["url"].url,
            attributes["image"]["large_url"].url,
            attributes["image"]["url"].url,
            attributes["post_file"]["default_thumbnail"]["url"].url,
            attributes["thumbnail_url"].url,
        ]

        return Post(
            id: id,
            title: attributes["title"].string ?? "Untitled post",
            creatorID: json["relationships"]["campaign"]["data"]["id"].string,
            creatorName: included["campaign/\(campaignID)"]?["attributes"]["name"].string,
            publishedAt: attributes["published_at"].string.flatMap(parseDate),
            thumbnailURL: thumbnails.compactMap { $0 }.first,
            duration: file?.duration,
            media: media
        )
    }

    // MARK: - Finding the stream

    private struct PlayableFile {
        let media: Post.Media
        let url: URL
        let duration: Double?
    }

    private static func playableFile(in post: JSON, included: [String: JSON]) -> PlayableFile? {
        let attributes = post["attributes"]
        let postType = attributes["post_type"].string ?? ""
        let postIsAudio = postType.contains("audio") || postType.contains("podcast")

        // Most video and audio posts carry their stream here. Image posts use it too, so check the type.
        let file = attributes["post_file"]
        if let url = file["url"].url,
           let media = mediaKind(name: file["name"].string, url: url, mimeType: nil, isAudioHint: postIsAudio) {
            return PlayableFile(
                media: media,
                url: url,
                duration: file["full_content_duration"].double ?? file["duration"].double
            )
        }

        // Otherwise look at the media attached to, or placed inside, the post.
        for relationship in ["audio", "media", "attachments_media"] {
            for reference in post["relationships"][relationship]["data"].items {
                guard let id = reference["id"].string,
                      let item = included["media/\(id)"]?["attributes"] else { continue }
                let display = item["display"]
                guard let url = display["url"].url
                        ?? display["viewer_playback_data"]["url"].url
                        ?? item["download_url"].url,
                      let media = mediaKind(
                        name: item["file_name"].string,
                        url: url,
                        mimeType: item["mimetype"].string,
                        isAudioHint: relationship == "audio" || item["media_type"].string == "audio"
                      )
                else { continue }
                return PlayableFile(media: media, url: url, duration: display["duration"].double)
            }
        }
        return nil
    }

    private static func mediaKind(name: String?, url: URL, mimeType: String?, isAudioHint: Bool) -> Post.Media? {
        if let mimeType = mimeType?.lowercased() {
            if mimeType.contains("mpegurl") { return isAudioHint ? .audio : .video }
            if mimeType.hasPrefix("video/") { return .video }
            if mimeType.hasPrefix("audio/") { return .audio }
            return nil
        }
        // The link comes first: an uploaded "talk.mp3" can still be served as an HLS playlist.
        let extensions = [url.pathExtension, ((name ?? "") as NSString).pathExtension].map { $0.lowercased() }
        for pathExtension in extensions {
            switch pathExtension {
            case "m3u8": return isAudioHint ? .audio : .video
            case "mp4", "m4v", "mov": return .video
            case "mp3", "m4a", "aac", "wav", "aif", "aiff", "flac": return .audio
            default: continue
            }
        }
        return name == "video" ? .video : nil
    }

    private static func embeddedMedia(_ attributes: JSON) -> Post.Media? {
        let embed = attributes["embed"]
        guard let url = embed["url"].url else { return nil }
        if let id = youTubeID(in: url) { return .youTube(id: id) }
        guard attributes["post_type"].string?.contains("video") == true else { return nil }
        return .external(provider: embed["provider"].string ?? url.host() ?? "another site")
    }

    static func youTubeID(in url: URL) -> String? {
        guard let host = url.host()?.lowercased() else { return nil }
        let candidate: String?
        if host == "youtu.be" {
            candidate = url.pathComponents.dropFirst().first
        } else if host == "youtube.com" || host.hasSuffix(".youtube.com") || host.hasSuffix("youtube-nocookie.com") {
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let parts = url.pathComponents.dropFirst()
            if let id = query?.first(where: { $0.name == "v" })?.value {
                candidate = id
            } else if let first = parts.first, ["embed", "live", "shorts", "v"].contains(first) {
                candidate = parts.dropFirst().first
            } else {
                candidate = nil
            }
        } else {
            candidate = nil
        }
        guard let candidate, candidate.count == 11,
              candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        return candidate
    }

    private static let wholeSeconds = ISO8601DateFormatter()
    private static let fractionalSeconds: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static func parseDate(_ text: String) -> Date? {
        fractionalSeconds.date(from: text) ?? wholeSeconds.date(from: text)
    }

    // MARK: - Networking

    private static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }()

    #if DEBUG
    /// Lets the Simulator run against a stand-in for Patreon.
    static let base = ProcessInfo.processInfo.environment["PATRONTV_API"].flatMap(URL.init(string:))
        ?? URL(string: "https://www.patreon.com")!
    #else
    static let base = URL(string: "https://www.patreon.com")!
    #endif

    private struct Reply {
        let response: HTTPURLResponse
        let body: JSON?
    }

    private func get(_ path: String, _ query: [String: String] = [:]) async throws -> JSON {
        try Self.checked(await send(path, query))
    }

    private func send(_ path: String, _ query: [String: String] = [:], body: [String: Any]? = nil) async throws -> Reply {
        var components = URLComponents(string: "\(Self.base.absoluteString)/api/\(path)")!
        components.queryItems = [URLQueryItem(name: "json-api-version", value: "1.0")]
            + query.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, but servers read it as a space. Cursors can contain one.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")

        var request = URLRequest(url: components.url!)
        request.setValue(cookies.header, forHTTPHeaderField: "Cookie")
        request.setValue("application/vnd.api+json, application/json", forHTTPHeaderField: "Accept")
        request.setValue("PatronTV/1.3 (tvOS; personal use)", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/vnd.api+json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await Self.urlSession.data(for: request, delegate: PatreonOnlyRedirects())
        guard let httpResponse = response as? HTTPURLResponse else { throw PatreonError.unreadable }

        #if DEBUG
        print("\(request.httpMethod ?? "GET") /api/\(path) → \(httpResponse.statusCode), \(data.count) bytes")
        #endif
        return Reply(response: httpResponse, body: try? JSONDecoder().decode(JSON.self, from: data))
    }

    /// The reply's content, or the reason there isn't any.
    private static func checked(_ reply: Reply) throws -> JSON {
        let status = reply.response.statusCode
        switch status {
        case 200..<300:
            guard let body = reply.body else { throw PatreonError.unreadable }
            return body
        case 401:
            throw PatreonError.signedOut
        case 403, 429, 503:
            // Patreon's own errors are JSON. An HTML page here comes from its bot protection.
            guard let body = reply.body else { throw PatreonError.blocked }
            throw PatreonError.server(status: status, detail: errorDetail(body))
        default:
            throw PatreonError.server(status: status, detail: reply.body.flatMap(errorDetail))
        }
    }

    private static func errorDetail(_ body: JSON) -> String? {
        body["errors"].items.first?["detail"].string
    }
}

/// The session cookie is as good as a password, so never let a redirect carry it to another site.
private final class PatreonOnlyRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        request.url?.scheme == PatreonAPI.base.scheme && request.url?.host() == PatreonAPI.base.host() ? request : nil
    }
}
