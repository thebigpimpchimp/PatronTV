import AVKit
import Combine
import SwiftUI

/// Plays a post in the app, or shows how to watch it when it's hosted elsewhere.
struct PostScreen: View {
    let post: Post

    var body: some View {
        switch post.media {
        case .video, .audio:
            PlayerScreen(post: post)
        case .youTube(let id):
            ElsewhereView(post: post, message: "\(post.creatorName ?? "The creator") hosts this one on YouTube. It opens in the YouTube app.", youTubeID: id)
        case .external(let provider):
            ElsewhereView(post: post, message: "\(post.creatorName ?? "The creator") hosts this one on \(provider), and that kind of video can’t play inside an Apple TV app.")
        }
    }
}

private struct PlayerScreen: View {
    private enum Phase {
        case loading
        case ready(URL)
        case failed(String)
    }

    let post: Post

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch phase {
            case .loading:
                ProgressView()
            case .ready(let url):
                PlayerView(
                    url: url,
                    post: post,
                    library: model.library,
                    startAt: model.history.resumePosition(for: post),
                    onProgress: { model.history.record(post, position: $0, duration: $1) },
                    onFinish: { dismiss() },
                    onFailure: { phase = .failed("Patreon didn’t send a working video for this post. Try again, or watch it on your phone.") }
                )
                .ignoresSafeArea()
            case .failed(let message):
                ElsewhereView(post: post, message: message) {
                    phase = .loading
                    Task { await load() }
                }
            }
        }
        .task {
            if case .loading = phase { await load() }
        }
    }

    private func load() async {
        guard let api = model.api else { return }
        do {
            phase = .ready(try await api.streamURL(forPost: post.id))
        } catch {
            if !Task.isCancelled { phase = .failed(error.localizedDescription) }
        }
    }
}

/// The standard tvOS player, plus resume and progress tracking.
private struct PlayerView: UIViewControllerRepresentable {
    let url: URL
    let post: Post
    let library: Library
    let startAt: Double?
    let onProgress: (_ position: Double, _ duration: Double) -> Void
    let onFinish: () -> Void
    let onFailure: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        context.coordinator.start(self, in: controller)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        private var settings: PlayerView?
        private var player: AVPlayer?
        private var timeObserver: Any?
        private var subscriptions = Set<AnyCancellable>()
        private var hasStarted = false

        func start(_ settings: PlayerView, in controller: AVPlayerViewController) {
            self.settings = settings
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)

            // Patreon's video host expects the same Referer that the website sends.
            let asset = AVURLAsset(url: settings.url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["Referer": "https://www.patreon.com/"],
            ])
            let item = AVPlayerItem(asset: asset)
            item.externalMetadata = [
                Self.metadata(.commonIdentifierTitle, settings.post.title),
                Self.metadata(.iTunesMetadataTrackSubTitle, settings.post.creatorName ?? ""),
            ]
            item.preferredMaximumResolution = settings.library.quality.maximumSize
            let player = AVPlayer(playerItem: item)
            showMenus(in: controller)
            self.player = player
            controller.player = player
            if settings.post.media == .audio { showArtwork(for: settings.post, in: controller) }

            item.publisher(for: \.status)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] status in self?.statusChanged(to: status) }
                .store(in: &subscriptions)

            NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.reportProgress()
                    self?.settings?.onFinish()
                }
                .store(in: &subscriptions)

            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 10, preferredTimescale: 1),
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportProgress() }
            }
        }

        /// Adds quality and Watch Later to the player's own controls.
        private func showMenus(in controller: AVPlayerViewController) {
            guard let settings else { return }
            let library = settings.library, post = settings.post
            let qualities = VideoQuality.allCases.map { quality in
                UIAction(title: quality.title, state: library.quality == quality ? .on : .off) { [weak self, weak controller] _ in
                    library.quality = quality
                    self?.player?.currentItem?.preferredMaximumResolution = quality.maximumSize
                    if let controller { self?.showMenus(in: controller) }
                }
            }
            let isSaved = library.isSaved(post)
            let save = UIAction(
                title: isSaved ? "Remove from Watch Later" : "Save to Watch Later",
                image: UIImage(systemName: isSaved ? "bookmark.fill" : "bookmark")
            ) { [weak self, weak controller] _ in
                library.toggleSaved(post)
                if let controller { self?.showMenus(in: controller) }
            }
            let quality = UIMenu(title: "Video Quality", image: UIImage(systemName: "gearshape"), options: .singleSelection, children: qualities)
            controller.transportBarCustomMenuItems = post.media == .audio ? [save] : [save, quality]
        }

        func stop() {
            subscriptions.removeAll()
            if let timeObserver { player?.removeTimeObserver(timeObserver) }
            timeObserver = nil
            player?.pause()
            if let progress = currentProgress, let onProgress = settings?.onProgress {
                // SwiftUI is mid-update here, so save on the next turn.
                Task { @MainActor in onProgress(progress.position, progress.duration) }
            }
            player?.replaceCurrentItem(with: nil)
            player = nil
            settings = nil
        }

        private func statusChanged(to status: AVPlayerItem.Status) {
            switch status {
            case .readyToPlay:
                guard !hasStarted else { return }
                hasStarted = true
                if let startAt = settings?.startAt {
                    player?.seek(to: CMTime(seconds: startAt, preferredTimescale: 600))
                }
                player?.play()
            case .failed:
                #if DEBUG
                print("Playback failed:", player?.currentItem?.error ?? "unknown")
                #endif
                settings?.onFailure()
            default:
                break
            }
        }

        private func reportProgress() {
            guard let progress = currentProgress else { return }
            settings?.onProgress(progress.position, progress.duration)
        }

        private var currentProgress: (position: Double, duration: Double)? {
            guard let item = player?.currentItem, item.duration.isNumeric else { return nil }
            return (item.currentTime().seconds, item.duration.seconds)
        }

        private func showArtwork(for post: Post, in controller: AVPlayerViewController) {
            guard let overlay = controller.contentOverlayView else { return }
            let artwork = UIHostingController(rootView: AudioArtwork(post: post))
            artwork.view.backgroundColor = .clear
            artwork.view.translatesAutoresizingMaskIntoConstraints = false
            controller.addChild(artwork)
            overlay.addSubview(artwork.view)
            NSLayoutConstraint.activate([
                artwork.view.topAnchor.constraint(equalTo: overlay.topAnchor),
                artwork.view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
                artwork.view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
                artwork.view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            ])
            artwork.didMove(toParent: controller)
        }

        private static func metadata(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item
        }
    }
}

private struct AudioArtwork: View {
    let post: Post

    var body: some View {
        VStack(spacing: 40) {
            RemoteImage(url: post.thumbnailURL, maxPixels: 1600)
                .frame(width: 800, height: 450)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(color: .black.opacity(0.4), radius: 40, y: 20)
            Text(post.title)
                .font(.title3)
                .bold()
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1100)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 80)
        .background {
            RemoteImage(url: post.thumbnailURL, maxPixels: 300)
                .blur(radius: 90, opaque: true)
                .overlay { Color.black.opacity(0.55) }
                .ignoresSafeArea()
        }
    }
}

/// For posts that can't play here: a button for YouTube, and a QR code for everything.
struct ElsewhereView: View {
    let post: Post
    let message: String
    var youTubeID: String?
    var retry: (() -> Void)?

    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var youTubeIsMissing = false

    var body: some View {
        HStack(spacing: 120) {
            VStack(alignment: .leading, spacing: 30) {
                Text(post.title)
                    .font(.title2)
                    .fontWeight(.bold)
                    .lineLimit(3)
                Text(youTubeIsMissing ? "The YouTube app isn’t on this Apple TV. Install it first, or scan the code." : message)
                    .foregroundStyle(.secondary)
                HStack(spacing: 28) {
                    if let youTubeID {
                        Button("Open in YouTube") {
                            openURL(URL(string: "youtube://watch/\(youTubeID)")!) { accepted in
                                youTubeIsMissing = !accepted
                            }
                        }
                    }
                    if let retry {
                        Button("Try Again", action: retry)
                    }
                    Button("Close") { dismiss() }
                }
                .padding(.top, 12)
            }
            .frame(width: 800, alignment: .leading)

            VStack(spacing: 26) {
                QRCode(url: post.webURL).frame(width: 380, height: 380)
                Text("Scan to watch on your phone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 460)
            .padding(48)
            .glassPanel()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RemoteImage(url: post.thumbnailURL, maxPixels: 300)
                .blur(radius: 90, opaque: true)
                .overlay { Color.black.opacity(0.65) }
                .ignoresSafeArea()
        }
    }
}
