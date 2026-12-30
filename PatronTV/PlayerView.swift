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
        case ready(VideoStream)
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
            case .ready(let stream):
                PlayerView(
                    stream: stream,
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
            let url = try await api.streamURL(forPost: post.id)
            phase = .ready(post.media == .audio ? VideoStream(url: url) : await VideoStream.load(url))
        } catch {
            if !Task.isCancelled { phase = .failed(error.localizedDescription) }
        }
    }
}

/// The standard tvOS player, plus resume, progress tracking and a choice of quality.
private struct PlayerView: UIViewControllerRepresentable {
    let stream: VideoStream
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
        private weak var controller: AVPlayerViewController?
        private var player: AVPlayer?
        private var timeObserver: Any?
        private var subscriptions = Set<AnyCancellable>()
        private var supplier: PlaylistSupplier?
        private var badge: QualityBadge?

        /// Where to start once the video is ready. Nil after it has started.
        private var start: (position: Double?, plays: Bool)?
        /// The quality on screen right now, as measured from the picture.
        private var shownHeight: Int?

        func start(_ settings: PlayerView, in controller: AVPlayerViewController) {
            self.settings = settings
            self.controller = controller
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)

            let player = AVPlayer()
            self.player = player
            controller.player = player
            if settings.post.media == .audio {
                embed(AudioArtwork(post: settings.post), in: controller)
            } else {
                let badge = QualityBadge()
                self.badge = badge
                embed(QualityBadgeView(badge: badge), in: controller)
            }
            showMenus()
            load(at: settings.startAt, plays: true)

            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 10, preferredTimescale: 1),
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportProgress() }
            }
        }

        /// Loads the video at the chosen quality.
        private func load(at position: Double?, plays: Bool, fixesQuality: Bool = true) {
            guard let settings, let player else { return }
            let quality = settings.library.quality
            let item: AVPlayerItem
            if fixesQuality, let height = settings.stream.height(for: quality) {
                let (asset, supplier) = settings.stream.asset(only: height)
                self.supplier = supplier
                item = AVPlayerItem(asset: asset)
            } else {
                supplier = nil
                item = AVPlayerItem(asset: settings.stream.asset())
                if let height = quality.height {
                    item.preferredMaximumResolution = CGSize(width: height * 16 / 9, height: height)
                }
            }
            start = (position, plays)
            shownHeight = nil

            subscriptions.removeAll()
            item.publisher(for: \.status)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] status in self?.statusChanged(to: status) }
                .store(in: &subscriptions)
            item.publisher(for: \.presentationSize)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] size in self?.pictureChanged(to: size) }
                .store(in: &subscriptions)
            NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.reportProgress()
                    self?.settings?.onFinish()
                }
                .store(in: &subscriptions)

            describe(item)
            player.replaceCurrentItem(with: item)
        }

        private func choose(_ quality: VideoQuality) {
            guard let settings, let player, quality != settings.library.quality else { return }
            settings.library.quality = quality
            reportProgress()
            let position = start?.position ?? player.currentTime().seconds
            badge?.show(quality.height == nil ? "Switching to Automatic" : "Switching to \(quality.title)", until: nil)
            load(at: position, plays: player.timeControlStatus != .paused || start?.plays == true)
            showMenus()
        }

        /// Shows the quality that's really playing, wherever the choice came from.
        private func pictureChanged(to size: CGSize) {
            guard settings?.post.media != .audio, size.width > 0, size.height > 0 else { return }
            let height = VideoQuality.height(of: size), isFirst = shownHeight == nil
            guard height != shownHeight else { return }
            shownHeight = height
            if let item = player?.currentItem { describe(item) }
            showMenus()
            // After that, automatic changes only show with the player's controls.
            if isFirst || badge?.text != nil { badge?.show("\(height)p", until: .now + 6) }
        }

        /// The text above the progress bar.
        private func describe(_ item: AVPlayerItem) {
            guard let post = settings?.post else { return }
            let details = [post.creatorName, shownHeight.map { "Playing in \($0)p" }].compactMap { $0 }.joined(separator: " · ")
            item.externalMetadata = [
                Self.metadata(.commonIdentifierTitle, post.title),
                Self.metadata(.iTunesMetadataTrackSubTitle, details),
            ]
        }

        /// Adds quality and Watch Later to the player's own controls.
        private func showMenus() {
            guard let settings, let controller else { return }
            let library = settings.library, post = settings.post
            let isSaved = library.isSaved(post)
            let save = UIAction(
                title: isSaved ? "Remove from Watch Later" : "Save to Watch Later",
                image: UIImage(systemName: isSaved ? "bookmark.fill" : "bookmark")
            ) { [weak self] _ in
                library.toggleSaved(post)
                self?.showMenus()
            }
            controller.transportBarCustomMenuItems = post.media == .audio ? [save] : [save, qualityMenu(settings)]
        }

        /// Lists only the qualities this video has.
        private func qualityMenu(_ settings: PlayerView) -> UIMenu {
            let heights = settings.stream.heights, current = settings.stream.height(for: settings.library.quality)
            var choices: [UIAction]
            if heights.count > 1 {
                let playing = current == nil ? shownHeight.map { " (\($0)p Now)" } ?? "" : ""
                choices = [UIAction(title: "Automatic" + playing, state: current == nil ? .on : .off) { [weak self] _ in self?.choose(.automatic) }]
                choices += heights.map { height in
                    UIAction(title: "\(height)p", state: height == current ? .on : .off) { [weak self] _ in
                        self?.choose(VideoQuality(height: height))
                    }
                }
            } else {
                let only = (heights.first ?? shownHeight).map { "Only Comes in \($0)p" } ?? "Only Comes in One Quality"
                choices = [UIAction(title: only, attributes: .disabled) { _ in }]
            }
            return UIMenu(title: "Video Quality", image: UIImage(systemName: "gearshape"), options: .singleSelection, children: choices)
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
                guard let start, let player else { return }
                self.start = nil
                if let position = start.position {
                    player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                }
                if start.plays { player.play() }
            case .failed:
                #if DEBUG
                print("Playback failed:", player?.currentItem?.error ?? "unknown")
                #endif
                if supplier != nil {
                    // Better the wrong quality than no video. The label still shows what's really playing.
                    load(at: start?.position ?? player?.currentTime().seconds, plays: true, fixesQuality: false)
                } else {
                    settings?.onFailure()
                }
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

        /// Puts a view between the video and the player's controls.
        private func embed(_ view: some View, in controller: AVPlayerViewController) {
            guard let overlay = controller.contentOverlayView else { return }
            let host = UIHostingController(rootView: view)
            host.view.backgroundColor = .clear
            host.view.translatesAutoresizingMaskIntoConstraints = false
            controller.addChild(host)
            overlay.addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.topAnchor.constraint(equalTo: overlay.topAnchor),
                host.view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
                host.view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            ])
            host.didMove(toParent: controller)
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

/// The quality in the corner, shown when a video starts and when the choice changes.
@MainActor
@Observable
private final class QualityBadge {
    private(set) var text: String?
    @ObservationIgnored private var hiding: Task<Void, Never>?

    func show(_ text: String, until end: ContinuousClock.Instant?) {
        self.text = text
        hiding?.cancel()
        guard let end else { return }
        hiding = Task {
            try? await Task.sleep(until: end)
            if !Task.isCancelled { self.text = nil }
        }
    }
}

private extension ContinuousClock.Instant {
    static func + (instant: Self, seconds: Int) -> Self { instant.advanced(by: .seconds(seconds)) }
}

private struct QualityBadgeView: View {
    let badge: QualityBadge

    var body: some View {
        VStack {
            if let text = badge.text {
                Text(text)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 14)
                    .glassPanel(cornerRadius: 40)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(.easeInOut(duration: 0.3), value: badge.text)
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
