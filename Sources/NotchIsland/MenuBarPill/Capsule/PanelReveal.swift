import SwiftUI
import QuartzCore

// The panel keeps its final layout throughout the reveal. Only the rendered
// surface changes size, so labels, cards and controls never have to reflow.
@MainActor
final class PanelReveal: ObservableObject {
    @Published private(set) var progress: Double = 0
    @Published private(set) var anchor = UnitPoint.top
    private(set) var running = false
    private var from = 0.0
    private var target = 0.0
    private var start = 0.0

    func align(center: CGFloat, frame: CGRect) {
        let x = min(1, max(0, (center - frame.minX) / frame.width))
        if x != anchor.x { anchor = UnitPoint(x: x, y: 0) }
    }

    // Keep the apparent width continuous when clicking a hover preview.
    func expand(fromWidth: CGFloat, toWidth: CGFloat) {
        progress = max(0, ((0.08 + 0.92 * progress) * fromWidth / toWidth - 0.08) / 0.92)
        begin(open: true, animated: true)
    }

    func begin(open: Bool, animated: Bool, now: Double = CACurrentMediaTime()) {
        from = progress
        target = open ? 1 : 0
        start = now
        running = animated && from != target
        if !running { progress = target }
    }

    func advance(at now: Double, finish: Bool = false) {
        guard running else { return }
        let opening = target > from
        let duration = (opening ? 0.5 : 0.32) * sqrt(abs(target - from))
        let t = max(0, (now - start) / duration)
        if finish || t >= 1 {
            progress = target
            running = false
            return
        }
        // Fast initial expansion, then a long soft landing. On dismissal,
        // start at rest and gather speed before settling into the pill.
        let remaining = opening ? pow(1 - t, 5) : pow(1 - t, 4) * (1 + 4 * t)
        progress = target + (from - target) * remaining
    }
}

struct PanelSurface<Content: View>: View {
    @ObservedObject var reveal: PanelReveal
    let content: Content

    var body: some View {
        content
            .scaleEffect(0.08 + 0.92 * reveal.progress, anchor: reveal.anchor)
            .opacity(reveal.progress)
    }
}

typealias PanelHost<Content: View> = NSHostingController<PanelSurface<Content>>
