import SwiftUI
import UIKit

/// Hides the small arrow tvOS draws beside the collapsed menu. There's no setting for it, so this looks for
/// the arrow itself. If a future tvOS changes it, nothing is found and the arrow simply comes back.
struct MenuArrowHider: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        private var link: CADisplayLink?
        #if DEBUG
        private let started = CACurrentMediaTime()
        #endif

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            guard window != nil else { return }
            link = CADisplayLink(target: self, selector: #selector(look))
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 2, maximum: 10, preferred: 5)
            link?.add(to: .main, forMode: .common)
        }

        @objc private func look() {
            guard let window else { return }
            #if DEBUG
            if let path = ProcessInfo.processInfo.environment["PATRONTV_TREE_FILE"], !FileManager.default.fileExists(atPath: path), CACurrentMediaTime() - started > 5 {
                var lines: [String] = []
                func note(_ view: UIView, _ depth: Int) {
                    let frame = view.convert(view.bounds, to: nil)
                    if frame.width < 420, frame.minX < 200, frame.minY < 200, frame.maxY > 60, frame.width > 0 {
                        lines.append("NODE \(depth) \(type(of: view)) \(frame.integral) layer=\(type(of: view.layer)) subs=\(view.layer.sublayers?.count ?? 0) image=\(String(describing: (view as? UIImageView)?.image))")
                    }
                    view.subviews.forEach { note($0, depth + 1) }
                }
                note(window, 0)
                try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            }
            #endif
            hideArrow(in: window, depth: 0)
        }

        private func hideArrow(in view: UIView, depth: Int) {
            // The menu never scrolls, so there's no need to search the videos.
            guard depth < 40, !(view is UIScrollView) else { return }
            if let image = (view as? UIImageView)?.image, String(describing: image).contains("chevron") {
                view.alpha = 0
            }
            view.subviews.forEach { hideArrow(in: $0, depth: depth + 1) }
        }
    }
}
