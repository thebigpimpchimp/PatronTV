import AVFoundation

/// A picture quality: a fixed one, or automatic when there's no height.
struct VideoQuality: Hashable, Identifiable {
    let height: Int?

    static let automatic = VideoQuality(height: nil)
    static let choices = [automatic] + [1080, 720, 480, 360].map { VideoQuality(height: $0) }

    var id: Self { self }
    var title: String { height.map { "\($0)p" } ?? "Automatic" }

    /// The usual name for a picture of this size: 1920 × 800 and 1080 × 1920 are both "1080p".
    static func height(of size: CGSize) -> Int {
        let long = max(size.width, size.height), short = min(size.width, size.height)
        let height = max(short, long * 9 / 16)
        let usual: [CGFloat] = [2160, 1440, 1080, 720, 540, 480, 360, 270, 240]
        return Int(usual.first { abs($0 - height) <= $0 * 0.04 } ?? height.rounded())
    }
}

/// A video and the qualities it comes in.
///
/// Apple's player treats a quality limit as a hint: it finishes what it has already loaded, and can
/// still choose something else. So for a fixed quality, this hands the player a list with only that one on it.
struct VideoStream {
    let url: URL
    private var lines: [Line] = []

    private enum Line {
        case other(String)
        case version(height: Int, text: String)
    }

    /// Best first. Empty when the video only comes in one.
    var heights: [Int] {
        Set(lines.compactMap { if case .version(let height, _) = $0 { height } else { nil } }).sorted(by: >)
    }

    init(url: URL) { self.url = url }

    /// Reads the list of versions. If that doesn't work, the video still plays, on automatic.
    static func load(_ url: URL) async -> VideoStream {
        var request = URLRequest(url: url, timeoutInterval: 8)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8), text.hasPrefix("#EXTM3U")
        else { return VideoStream(url: url) }
        return VideoStream(url: url, playlist: text, base: response.url ?? url)
    }

    init(url: URL, playlist: String, base: URL) {
        self.url = url
        var description: String?
        for line in playlist.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("#EXT-X-STREAM-INF:") {
                description = line
            } else if line.hasPrefix("#") {
                lines.append(.other(Self.absolute(line, base)))
            } else if let info = description {
                description = nil
                guard let size = Self.size(in: info), let address = URL(string: line, relativeTo: base) else { continue }
                lines.append(.version(height: VideoQuality.height(of: size), text: "\(info)\n\(address.absoluteString)"))
            }
        }
    }

    /// The closest the video has to the quality asked for, without going over if it can.
    func height(for quality: VideoQuality) -> Int? {
        guard let wanted = quality.height else { return nil }
        return heights.first { $0 <= wanted } ?? heights.last
    }

    /// The video's own list, minus every other quality.
    fileprivate func playlist(only height: Int) -> Data {
        let kept = lines.compactMap { line -> String? in
            switch line {
            case .other(let text): text
            case .version(let other, let text): other == height ? text : nil
            }
        }
        return Data((kept.joined(separator: "\n") + "\n").utf8)
    }

    private static func size(in description: String) -> CGSize? {
        guard let match = description.firstMatch(of: /RESOLUTION=(\d+)x(\d+)/),
              let width = Double(match.1), let height = Double(match.2) else { return nil }
        return CGSize(width: width, height: height)
    }

    /// The shortened list has no address of its own, so the links in it need to be complete.
    private static func absolute(_ line: String, _ base: URL) -> String {
        guard let match = line.firstMatch(of: /URI="([^"]*)"/), let address = URL(string: String(match.1), relativeTo: base) else { return line }
        return line.replacingCharacters(in: match.range, with: "URI=\"\(address.absoluteString)\"")
    }

    // MARK: - Playing

    /// Patreon's video host expects the same Referer that the website sends.
    private static let headers = ["Referer": "https://www.patreon.com/"]

    func asset() -> AVURLAsset {
        AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": Self.headers])
    }

    /// Keep the supplier for as long as the asset is in use.
    func asset(only height: Int) -> (asset: AVURLAsset, supplier: PlaylistSupplier) {
        let asset = AVURLAsset(url: PlaylistSupplier.address, options: ["AVURLAssetHTTPHeaderFieldsKey": Self.headers])
        let supplier = PlaylistSupplier(playlist: playlist(only: height))
        asset.resourceLoader.setDelegate(supplier, queue: .main)
        return (asset, supplier)
    }
}

/// Gives the player a playlist from memory. The video itself still comes straight from its host.
final class PlaylistSupplier: NSObject, AVAssetResourceLoaderDelegate {
    static let address = URL(string: "patrontv-playlist://video/playlist.m3u8")!
    private let playlist: Data

    init(playlist: Data) { self.playlist = playlist }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard request.request.url == Self.address else { return false }
        if let information = request.contentInformationRequest {
            information.contentType = "public.m3u-playlist"
            information.contentLength = Int64(playlist.count)
            information.isByteRangeAccessSupported = false
        }
        request.dataRequest?.respond(with: playlist)
        request.finishLoading()
        return true
    }
}
