import SwiftUI

struct GesturePreferences {
    static let tracksKey = "trackSwipesEnabled"
    static let volumeKey = "volumeSwipesEnabled"
    static let reverseTracksKey = "reverseTrackSwipes"
    static let reverseVolumeKey = "reverseVolumeSwipes"

    let tracks: Bool
    let volume: Bool
    let reverseTracks: Bool
    let reverseVolume: Bool

    init(_ store: UserDefaults = .standard) {
        tracks = store.object(forKey: Self.tracksKey) as? Bool ?? true
        volume = store.object(forKey: Self.volumeKey) as? Bool ?? true
        reverseTracks = store.bool(forKey: Self.reverseTracksKey)
        reverseVolume = store.bool(forKey: Self.reverseVolumeKey)
    }

    func resolve(_ action: PillSwipe.Action) -> PillSwipe.Action? {
        switch action {
        case .next: return tracks ? (reverseTracks ? .previous : .next) : nil
        case .previous: return tracks ? (reverseTracks ? .next : .previous) : nil
        case .volume(let delta): return volume ? .volume(reverseVolume ? -delta : delta) : nil
        }
    }
}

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
    private var vertical = TrackSwipe()
    nonisolated(unsafe) private var token: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let token { NSEvent.removeMonitor(token); self.token = nil }
        swipe.end()
        vertical.end()
        guard window != nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                self?.handle(event) == true
            }
            return handled ? nil : event
        }
    }

    deinit {
        if let token { NSEvent.removeMonitor(token) }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty,
              !event.modifierFlags.contains(.control),
              let window, event.window === window, !isHiddenOrHasHiddenAncestor,
              visibleRect.contains(convert(event.locationInWindow, from: nil)),
              NSEvent.pressedMouseButtons == 0, let media, media.state.hasMedia,
              !media.isScrubbing, !event.phase.contains(.cancelled) else {
            swipe.end(); vertical.end()
            return false
        }
        let preferences = GesturePreferences()
        if event.phase.contains(.began) { swipe.begin(); vertical.begin() }
        defer { if event.phase.contains(.ended) { vertical.end() } }
        if !media.otherPlayers.isEmpty,
           preferences.tracks,
           let direction = vertical.move(dx: -event.scrollingDeltaY, dy: event.scrollingDeltaX,
                                         natural: event.isDirectionInvertedFromDevice) {
            swipe.end()
            guard let resolved = preferences.resolve(direction == .next ? .next : .previous) else { return false }
            media.cyclePlayer(forward: resolved == .next)
            return true
        }
        defer { if event.phase.contains(.ended) { swipe.end() } }
        guard let action = swipe.move(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                                      natural: event.isDirectionInvertedFromDevice) else { return false }
        vertical.end()
        guard let resolved = preferences.resolve(action == .next ? .next : .previous) else { return false }
        switch resolved {
        case .next: media.nextTrack()
        case .previous: media.previousTrack()
        case .volume: return false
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
