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
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 5, maximum: 15, preferred: 10)
            link?.add(to: .main, forMode: .common)
        }

        @objc private func look() {
            guard let scene = window?.windowScene else { return }
            #if DEBUG
            record(scene)
            #endif
            for window in scene.windows { hideArrow(in: window.layer, of: window, depth: 0) }
        }

        /// The arrow is the only small thing drawn in the strip between the screen's edge and the menu.
        private static let strip = CGRect(x: 20, y: 50, width: 32, height: 70)

        private func hideArrow(in layer: CALayer, of window: UIWindow, depth: Int) {
            guard depth < 60, !(layer.delegate is UIScrollView) else { return }
            let frame = layer.convert(layer.bounds, to: window.layer)
            if frame.width > 2, frame.height > 8, Self.strip.contains(frame) {
                if layer.opacity != 0 { layer.opacity = 0 }
                return
            }
            layer.sublayers?.forEach { hideArrow(in: $0, of: window, depth: depth + 1) }
        }

        #if DEBUG
        private func record(_ scene: UIWindowScene) {
            guard let path = ProcessInfo.processInfo.environment["PATRONTV_TREE_FILE"], !FileManager.default.fileExists(atPath: path), CACurrentMediaTime() - started > 5 else { return }
            var lines: [String] = []
            for window in scene.windows {
                lines.append("NODE window \(type(of: window)) \(window.frame)")
                func note(_ layer: CALayer, _ depth: Int) {
                    let frame = layer.convert(layer.bounds, to: window.layer)
                    if frame.minX < 120, frame.minY < 130, frame.maxY > 40, frame.width < 500 || depth < 12 {
                        lines.append("NODE \(depth) \(type(of: layer)) of \(layer.delegate.map { String(describing: type(of: $0)) } ?? "-") \(frame.integral) opacity=\(layer.opacity) contents=\(layer.contents != nil)")
                    }
                    layer.sublayers?.forEach { note($0, depth + 1) }
                }
                note(window.layer, 0)
            }
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
        #endif
    }
}
