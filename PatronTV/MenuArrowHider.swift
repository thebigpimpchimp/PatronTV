import SwiftUI
import UIKit

/// Hides the small arrow tvOS draws beside the collapsed menu. There's no setting for it, so this looks for
/// the arrow itself. If a future tvOS changes it, nothing is found and the arrow simply comes back.
struct MenuArrowHider: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        private var link: CADisplayLink?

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
            if let path = ProcessInfo.processInfo.environment["PATRONTV_TREE_FILE"], CACurrentMediaTime().truncatingRemainder(dividingBy: 3) < 0.3 {
                let tree = window.perform(NSSelectorFromString("recursiveDescription"))?.takeUnretainedValue() as? String
                try? tree?.write(toFile: path, atomically: true, encoding: .utf8)
            }
            #endif
            hideArrow(in: window, depth: 0)
        }

        private func hideArrow(in view: UIView, depth: Int) {
            // The menu is near the top of the view tree, so there's no need to search the videos.
            guard depth < 14, !(view is UIScrollView) else { return }
            if let image = (view as? UIImageView)?.image, String(describing: image).contains("chevron") {
                view.alpha = 0
            }
            view.subviews.forEach { hideArrow(in: $0, depth: depth + 1) }
        }
    }
}
