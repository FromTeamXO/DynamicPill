import SwiftUI

struct TrackSwipe {
    enum Action { case next, previous }
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var tracking = false

    mutating func begin() {
        x = 0
        y = 0
        tracking = true
    }

    mutating func end() { tracking = false }

    mutating func move(dx: CGFloat, dy: CGFloat, natural: Bool) -> Action? {
        guard tracking else { return nil }
        // Follow physical finger motion regardless of the scrolling preference.
        x += natural ? dx : -dx
        y += abs(dy)
        if y >= 10 && y >= abs(x) {
            end()
            return nil
        }
        guard abs(x) >= 38, abs(x) > y * 1.6 else { return nil }
        end()
        return x > 0 ? .next : .previous
    }
}

// Observe only events delivered to this app. Leave button clicks, scrubber
// drags and file drops with their existing hit targets.
@MainActor
final class TrackSwipeSurface: NSView {
    weak var media: MediaRemoteController?
    private var swipe = TrackSwipe()
    nonisolated(unsafe) private var token: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let token { NSEvent.removeMonitor(token); self.token = nil }
        swipe.end()
        guard window != nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handle(event) == true ? nil : event
        }
    }

    deinit {
        if let token { NSEvent.removeMonitor(token) }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty,
              let window, event.window === window, !isHiddenOrHasHiddenAncestor,
              visibleRect.contains(convert(event.locationInWindow, from: nil)),
              NSEvent.pressedMouseButtons == 0, let media, media.state.hasMedia,
              !media.isScrubbing, !event.phase.contains(.cancelled) else {
            swipe.end()
            return false
        }
        if event.phase.contains(.began) { swipe.begin() }
        defer { if event.phase.contains(.ended) { swipe.end() } }
        guard let action = swipe.move(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                      natural: event.isDirectionInvertedFromDevice) else { return false }
        switch action {
        case .next: media.nextTrack()
        case .previous: media.previousTrack()
        }
        return true
    }
}

struct TrackSwipeRegion: NSViewRepresentable {
    let media: MediaRemoteController
    func makeNSView(context: Context) -> TrackSwipeSurface { TrackSwipeSurface(frame: .zero) }
    func updateNSView(_ view: TrackSwipeSurface, context: Context) { view.media = media }
}

// Hosted status items may forward unphased deltas. Lock the axis until
// lift-off so a volume sweep cannot also change the track.
struct PillSwipe {
    enum Action: Equatable { case next, previous, volume(Float) }
    private enum Axis { case horizontal, vertical }
    private var axis: Axis?
    private var last: TimeInterval?
    private var fired = false
    private var x: CGFloat = 0
    private var y: CGFloat = 0

    mutating func sample(time: TimeInterval, phase: NSEvent.Phase, momentum: Bool,
                         dx: CGFloat, dy: CGFloat, natural: Bool) -> Action? {
        if momentum || !phase.intersection([.cancelled, .ended, .mayBegin]).isEmpty {
            self = PillSwipe()
            return nil
        }
        if phase.contains(.began) || (phase.isEmpty && time - (last ?? time) > 0.32) {
            self = PillSwipe()
        }
        last = time
        guard !fired else { return nil }
        x += natural ? dx : -dx
        // Positive wheel deltas move content down with natural scrolling.
        y += natural ? -dy : dy
        if axis == nil {
            if abs(x) >= 12 && abs(x) > abs(y) * 1.6 { axis = .horizontal }
            if abs(y) >= 12 && abs(y) > abs(x) * 1.6 { axis = .vertical }
        }
        switch axis {
        case .horizontal where abs(x) >= 38:
            fired = true
            return x > 0 ? .next : .previous
        case .vertical where abs(y) >= 12:
            // Two percentage points per step, with a cap on accelerated deltas.
            let steps = min(3, max(-3, (y / 12).rounded(.towardZero)))
            y = y.truncatingRemainder(dividingBy: 12)
            return .volume(Float(steps) * 0.02)
        default: return nil
        }
    }
}
