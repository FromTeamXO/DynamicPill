import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("Playback Transition Notifications")
@MainActor
struct PlaybackTransitionTests {
    private func makeTrack(
        bundleID: String = PlaybackDeck.music,
        appName: String = "Music",
        title: String = "Barsaat",
        artist: String = "Armaan Malik",
        elapsed: TimeInterval = 93,
        duration: TimeInterval = 217,
        isPlaying: Bool
    ) -> NowPlayingState {
        NowPlayingState(
            title: title,
            artist: artist,
            album: "",
            artwork: nil,
            sourceBundleID: bundleID,
            sourceAppName: appName,
            sourceAppIcon: nil,
            duration: duration,
            elapsedTime: elapsed,
            playbackRate: isPlaying ? 1 : 0,
            isPlaying: isPlaying
        )
    }

    @Test("Cold start captures baseline silently without emitting alerts")
    func coldStartIsSilent() {
        var detector = PlaybackTransitionDetector(pauseDebounce: 0.28)
        #expect(detector.ingest(state: makeTrack(isPlaying: true)) == .none)

        var pausedStart = PlaybackTransitionDetector(pauseDebounce: 0.28)
        #expect(pausedStart.ingest(state: makeTrack(isPlaying: false)) == .none)
        #expect(pausedStart.confirmPendingPause() == nil)
    }

    @Test("Real pause then resume on same track emits paused and played")
    func pauseAndResume() {
        var detector = PlaybackTransitionDetector(pauseDebounce: 0.28)
        #expect(detector.ingest(state: makeTrack(isPlaying: true)) == .none)

        let pauseDecision = detector.ingest(state: makeTrack(elapsed: 100, isPlaying: false))
        guard case .schedulePause(let pending, let delay) = pauseDecision else {
            Issue.record("Expected schedulePause, got \(pauseDecision)")
            return
        }
        #expect(delay == 0.28)
        #expect(pending.kind == .paused)
        #expect(pending.title == "Barsaat")

        let confirmed = detector.confirmPendingPause()
        #expect(confirmed?.kind == .paused)
        #expect(confirmed?.elapsedTime == 100)

        let resumeDecision = detector.ingest(state: makeTrack(elapsed: 100, isPlaying: true))
        guard case .emitPlayed(let played) = resumeDecision else {
            Issue.record("Expected emitPlayed, got \(resumeDecision)")
            return
        }
        #expect(played.kind == .played)
        #expect(played.notificationID == "playback|playing|com.apple.Music|Barsaat")
    }

    @Test("Track skip with brief pause cancels pending pause and emits zero alerts")
    func trackSkipSuppressesPause() {
        var detector = PlaybackTransitionDetector(pauseDebounce: 0.28)
        _ = detector.ingest(state: makeTrack(title: "Track A", isPlaying: true))

        let pause = detector.ingest(state: makeTrack(title: "Track A", isPlaying: false))
        guard case .schedulePause = pause else {
            Issue.record("Expected pending pause before track skip")
            return
        }

        let skip = detector.ingest(state: makeTrack(title: "Track B", isPlaying: true))
        #expect(skip == .cancelPendingPause)
        #expect(detector.confirmPendingPause() == nil)
    }

    @Test("Rapid buffer pause-and-resume cancels both notifications")
    func briefBufferBlipSuppressed() {
        var detector = PlaybackTransitionDetector(pauseDebounce: 0.28)
        _ = detector.ingest(state: makeTrack(isPlaying: true))

        guard case .schedulePause = detector.ingest(state: makeTrack(isPlaying: false)) else {
            Issue.record("Expected pending pause")
            return
        }

        // Resumes before confirmPendingPause() fires -> zero popup flicker
        #expect(detector.ingest(state: makeTrack(isPlaying: true)) == .cancelPendingPause)
        #expect(detector.confirmPendingPause() == nil)
    }

    @Test("Automatic track-to-track change and tab close stay silent")
    func trackChangeAndTabCloseSilent() {
        var detector = PlaybackTransitionDetector(pauseDebounce: 0.28)
        _ = detector.ingest(state: makeTrack(title: "Song 1", isPlaying: true))
        #expect(detector.ingest(state: makeTrack(title: "Song 2", isPlaying: true)) == .none)

        guard case .schedulePause = detector.ingest(state: makeTrack(title: "Song 2", isPlaying: false)) else {
            Issue.record("Expected pending pause")
            return
        }
        // Closing player / browser tab clears media and cancels pending pause.
        #expect(detector.ingest(state: NowPlayingState()) == .cancelPendingPause)
        #expect(detector.confirmPendingPause() == nil)
    }

    @Test("Preferences and AlertCategory keep playbackState ON and trackChange OFF by default")
    func playbackStateAlertPreferences() {
        let suite = "dp.playbackalerts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = WorkspacePreferences(defaults: defaults)
        #expect(prefs.playbackStateAlertsEnabled == true)
        #expect(prefs.trackChangeAlertsEnabled == false)
        prefs.setPlaybackStateAlertsEnabled(false)
        #expect(WorkspacePreferences(defaults: defaults).playbackStateAlertsEnabled == false)

        let haptics = HapticFeedbackManager(defaults: defaults)
        #expect(haptics.isAlertEnabled(.playbackState) == true)
        #expect(haptics.isAlertEnabled(.trackChange) == false)
        #expect(AlertCategory.playbackState.defaultEnabled == true)
    }

    @Test("Notification subtitle includes artist or browser platform plus elapsed / total")
    func notificationSubtitleFormatting() {
        let musicEvent = PlaybackTransitionEvent(
            kind: .paused,
            sourceBundleID: PlaybackDeck.music,
            sourceAppName: "Music",
            title: "Barsaat",
            artist: "Armaan Malik",
            elapsedTime: 93,
            duration: 217,
            platformDisplayName: nil
        )
        #expect(PlaybackDisplayFormatter.notificationSubtitle(for: musicEvent) == "Armaan Malik · 1:33 / 3:37")

        let ytEvent = PlaybackTransitionEvent(
            kind: .played,
            sourceBundleID: "com.google.Chrome",
            sourceAppName: "Google Chrome",
            title: "SwiftUI Deep Dive",
            artist: "Audio output",
            elapsedTime: 65,
            duration: 600,
            platformDisplayName: "YouTube"
        )
        #expect(PlaybackDisplayFormatter.notificationSubtitle(for: ytEvent) == "YouTube · Google Chrome · 1:05 / 10:00")

        let payloadPlaying = NotificationDropdownPayload(
            id: "playback|playing",
            iconName: "play.fill",
            title: "Barsaat",
            subtitle: "Armaan Malik · 1:33 / 3:37",
            eyebrowOverride: "PLAYING",
            isPlaying: true
        )
        let payloadPaused = NotificationDropdownPayload(
            id: "playback|playing",
            iconName: "play.fill",
            title: "Barsaat",
            subtitle: "Armaan Malik · 1:33 / 3:37",
            eyebrowOverride: "PAUSED",
            isPlaying: false
        )
        #expect(payloadPlaying != payloadPaused)
    }
}
