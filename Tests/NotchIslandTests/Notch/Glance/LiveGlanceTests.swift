import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("Notch Live Glance Summary")
@MainActor
struct LiveGlanceTests {
    @Test("Priority selects playing media > active timer > paused media > meeting > transfer > idle")
    func selectionPriority() {
        let playing = LiveGlanceSummary.build(
            hasMedia: true,
            isMediaPlaying: true,
            otherPlayers: [(bundleID: "com.spotify.client", label: "Spotify", isPlaying: false, symbol: "pause.circle")],
            timerText: "04:12",
            isMicActive: true,
            isMicMuted: false,
            isCameraActive: false,
            airDropActive: false,
            stagedFileCount: 2,
            volumeAlertName: nil,
            latestDownloadName: nil
        )
        #expect(playing.primary == .media)
        #expect(playing.targetTab == .music)
        #expect(playing.secondaryChips.map(\.id) == ["other.com.spotify.client", "clock.live", "meeting.live"])

        let pausedWithTimer = LiveGlanceSummary.build(
            hasMedia: true,
            isMediaPlaying: false,
            timerText: "02:30",
            isMicActive: false,
            isMicMuted: false,
            isCameraActive: false,
            airDropActive: false,
            stagedFileCount: 0,
            volumeAlertName: nil,
            latestDownloadName: nil
        )
        #expect(pausedWithTimer.primary == .timer)
        #expect(pausedWithTimer.targetTab == .clock)
        #expect(pausedWithTimer.secondaryChips.isEmpty)

        let pausedOnly = LiveGlanceSummary.build(
            hasMedia: true,
            isMediaPlaying: false,
            timerText: nil,
            isMicActive: true,
            isMicMuted: false,
            isCameraActive: false,
            airDropActive: false,
            stagedFileCount: 0,
            volumeAlertName: nil,
            latestDownloadName: nil
        )
        #expect(pausedOnly.primary == .media)
        #expect(pausedOnly.secondaryChips.map(\.id) == ["meeting.live"])

        let meetingOnly = LiveGlanceSummary.build(
            hasMedia: false,
            isMediaPlaying: false,
            timerText: nil,
            isMicActive: false,
            isMicMuted: true,
            isCameraActive: false,
            airDropActive: false,
            stagedFileCount: 0,
            volumeAlertName: "USB Drive",
            latestDownloadName: nil
        )
        #expect(meetingOnly.primary == .meeting)
        #expect(meetingOnly.secondaryChips.map(\.id) == ["volume.live"])

        let transferOnly = LiveGlanceSummary.build(
            hasMedia: false,
            isMediaPlaying: false,
            timerText: nil,
            isMicActive: false,
            isMicMuted: false,
            isCameraActive: false,
            airDropActive: true,
            stagedFileCount: 3,
            volumeAlertName: nil,
            latestDownloadName: nil
        )
        #expect(transferOnly.primary == .transfer)
        #expect(transferOnly.targetTab == .fileTray)
        #expect(transferOnly.secondaryChips.isEmpty)

        let idle = LiveGlanceSummary.build(
            hasMedia: false,
            isMediaPlaying: false,
            timerText: nil,
            isMicActive: false,
            isMicMuted: false,
            isCameraActive: false,
            airDropActive: false,
            stagedFileCount: 0,
            volumeAlertName: nil,
            latestDownloadName: nil
        )
        #expect(idle.primary == .idle)
        #expect(idle.targetTab == nil)
        #expect(idle.secondaryChips.isEmpty)
    }

    @Test("PlatformTileCache renders and caches browser theme tile")
    func platformTileCache() {
        let theme = MediaPlatformTheme.detect(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Demo",
            artist: "",
            album: "",
            host: "youtube.com"
        )!
        let first = PlatformTileCache.tile(for: theme, side: 40)
        let second = PlatformTileCache.tile(for: theme, side: 40)
        #expect(first === second)
        #expect(first.size.width == 40)
        #expect(first.size.height == 40)
    }
}
