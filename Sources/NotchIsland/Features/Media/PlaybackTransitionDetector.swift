import Foundation

/// Pure, clock-agnostic detector that emits notifications strictly for real Play <-> Pause
/// toggles (e.g., Bluetooth earphones, AirPods, keyboard media keys, Control Center) while
/// suppressing cold-start baselines, automatic track-to-track changes, tab closes, and
/// brief pause/buffer blips during track skips.
struct PlaybackTransitionEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case played
        case paused
    }

    let kind: Kind
    let sourceBundleID: String
    let sourceAppName: String
    let title: String
    let artist: String
    let elapsedTime: TimeInterval
    let duration: TimeInterval
    let platformDisplayName: String?

    var isPlaying: Bool { kind == .played }

    var notificationID: String {
        let stateKey = kind == .played ? "playing" : "paused"
        return "playback|\(stateKey)|\(sourceBundleID)|\(title)"
    }
}

enum PlaybackTransitionDecision: Equatable, Sendable {
    /// No notification should be emitted right now.
    case none
    /// Cancel any pending delayed pause alert (track skipped, resumed quickly, or closed).
    case cancelPendingPause
    /// Wait `delay` seconds on the same track/source before emitting a `.paused` alert.
    case schedulePause(PlaybackTransitionEvent, delay: TimeInterval)
    /// Emit a `.played` alert immediately.
    case emitPlayed(PlaybackTransitionEvent)
}

struct PlaybackTransitionDetector: Sendable {
    static let defaultPauseDebounce: TimeInterval = 0.28

    private struct Baseline: Equatable, Sendable {
        let sourceBundleID: String
        let title: String
        let isPlaying: Bool
    }

    private var baseline: Baseline?
    private var pendingPause: PlaybackTransitionEvent?
    private var hasEmittedPauseForCurrentStop = false
    private let pauseDebounce: TimeInterval

    init(pauseDebounce: TimeInterval = Self.defaultPauseDebounce) {
        self.pauseDebounce = max(0, pauseDebounce)
    }

    mutating func reset() {
        baseline = nil
        pendingPause = nil
        hasEmittedPauseForCurrentStop = false
    }

    mutating func ingest(
        state: NowPlayingState,
        platformDisplayName: String? = nil
    ) -> PlaybackTransitionDecision {
        // Closing a browser tab or quitting a player clears media; never emit a fake Pause.
        guard state.hasMedia else {
            let hadPending = pendingPause != nil
            baseline = nil
            pendingPause = nil
            hasEmittedPauseForCurrentStop = false
            return hadPending ? .cancelPendingPause : .none
        }

        let current = Baseline(
            sourceBundleID: state.sourceBundleID,
            title: state.title,
            isPlaying: state.isPlaying
        )

        // Cold start: capture baseline silently without spamming on launch.
        guard let previous = baseline else {
            baseline = current
            hasEmittedPauseForCurrentStop = false
            return .none
        }

        // Track or source changed (including automatic song advance or track skip).
        // Cancel any pending pause from the previous track so skips stay silent.
        if previous.sourceBundleID != current.sourceBundleID || previous.title != current.title {
            let hadPending = pendingPause != nil
            baseline = current
            pendingPause = nil
            hasEmittedPauseForCurrentStop = false
            return hadPending ? .cancelPendingPause : .none
        }

        // Same track & source: check whether Play <-> Pause actually changed.
        if previous.isPlaying == current.isPlaying {
            return .none
        }

        baseline = current
        let event = PlaybackTransitionEvent(
            kind: current.isPlaying ? .played : .paused,
            sourceBundleID: state.sourceBundleID,
            sourceAppName: state.sourceAppName,
            title: state.title,
            artist: state.artist,
            elapsedTime: state.elapsedTime,
            duration: state.duration,
            platformDisplayName: platformDisplayName
        )

        if current.isPlaying {
            // If we never actually emitted the previous Pause alert (short buffer blip),
            // suppress the matching Play alert too so nothing flickers.
            if pendingPause != nil && !hasEmittedPauseForCurrentStop {
                pendingPause = nil
                return .cancelPendingPause
            }
            pendingPause = nil
            hasEmittedPauseForCurrentStop = false
            return .emitPlayed(event)
        } else {
            pendingPause = event
            hasEmittedPauseForCurrentStop = false
            return .schedulePause(event, delay: pauseDebounce)
        }
    }

    /// Confirms a previously scheduled pause once `pauseDebounce` has elapsed.
    /// Returns the event only if the user is still paused on the exact same track/source.
    mutating func confirmPendingPause() -> PlaybackTransitionEvent? {
        guard let pending = pendingPause,
              let baseline,
              !baseline.isPlaying,
              baseline.sourceBundleID == pending.sourceBundleID,
              baseline.title == pending.title else {
            pendingPause = nil
            return nil
        }
        pendingPause = nil
        hasEmittedPauseForCurrentStop = true
        return pending
    }
}
