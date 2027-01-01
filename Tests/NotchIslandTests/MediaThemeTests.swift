import Foundation
import Testing
@testable import NotchIsland

@Suite("Media Platform Themes & Playback Speed")
struct MediaThemeTests {
    @Test("MediaPlatformTheme detects all social/web platforms and returns nil for dedicated music apps")
    func detectPlatforms() {
        let safari = "com.apple.Safari"
        let chrome = "com.google.Chrome"

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Lo-fi Beats - YouTube Music", artist: "", album: ""
        )?.id == "youtube_music")

        #expect(MediaPlatformTheme.detect(
            bundleID: chrome, appName: "Google Chrome",
            title: "Swift Concurrency Deep Dive - YouTube", artist: "", album: ""
        )?.id == "youtube")

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Post on X", artist: "X (Twitter)", album: ""
        )?.id == "x")

        #expect(MediaPlatformTheme.detect(
            bundleID: chrome, appName: "Google Chrome",
            title: "Keynote Replay - LinkedIn", artist: "", album: ""
        )?.id == "linkedin")

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Reel · Instagram", artist: "", album: ""
        )?.id == "instagram")

        #expect(MediaPlatformTheme.detect(
            bundleID: "com.hnc.Discord", appName: "Discord",
            title: "Voice Chat", artist: "", album: ""
        )?.id == "discord")

        #expect(MediaPlatformTheme.detect(
            bundleID: chrome, appName: "Google Chrome",
            title: "Cooking Hack - TikTok", artist: "", album: ""
        )?.id == "tiktok")

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Live Coding - Twitch", artist: "", album: ""
        )?.id == "twitch")

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Trailer - Netflix", artist: "", album: ""
        )?.id == "netflix")

        #expect(MediaPlatformTheme.detect(
            bundleID: chrome, appName: "Google Chrome",
            title: "r/macapps clip - Reddit", artist: "", album: ""
        )?.id == "reddit")

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Watch - Facebook", artist: "", album: ""
        )?.id == "facebook")

        #expect(MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Short Film - Vimeo", artist: "", album: ""
        )?.id == "vimeo")

        // Generic browser fallback
        let generic = MediaPlatformTheme.detect(
            bundleID: safari, appName: "Safari",
            title: "Documentary Episode 1", artist: "Example Site", album: ""
        )
        #expect(generic != nil)
        #expect(generic?.displayName == "Safari")

        // Dedicated music apps must return nil
        #expect(MediaPlatformTheme.detect(
            bundleID: "com.apple.Music", appName: "Music",
            title: "Song Title", artist: "Artist", album: "Album"
        ) == nil)
        #expect(MediaPlatformTheme.detect(
            bundleID: "com.spotify.client", appName: "Spotify",
            title: "Song Title", artist: "Artist", album: "Album"
        ) == nil)
        #expect(MediaPlatformTheme.detect(
            bundleID: "org.videolan.vlc", appName: "VLC",
            title: "Movie.mp4", artist: "", album: ""
        ) == nil)
    }

    @Test("PlayerCommand.playbackRateScript validates browser IDs and rate bounds")
    func playbackRateScriptValidation() {
        let safariID = "com.apple.Safari"
        let chromeID = "com.google.Chrome"

        for rate in MediaPlatformTheme.supportedSpeeds {
            let safariScript = PlayerCommand.playbackRateScript(id: safariID, rate: rate)
            #expect(safariScript != nil)
            #expect(safariScript?.contains("playbackRate") == true)
            #expect(safariScript?.contains(String(format: "%.2f", rate)) == true)

            let chromeScript = PlayerCommand.playbackRateScript(id: chromeID, rate: rate)
            #expect(chromeScript != nil)
            #expect(chromeScript?.contains("playbackRate") == true)
        }

        // Invalid rates rejected
        for invalidRate in [0.0, -1.0, 5.0, Double.nan, Double.infinity] {
            #expect(PlayerCommand.playbackRateScript(id: safariID, rate: invalidRate) == nil)
            #expect(PlayerCommand.playbackRateScript(id: chromeID, rate: invalidRate) == nil)
        }

        // Non-web players rejected
        #expect(PlayerCommand.playbackRateScript(id: "com.apple.Music", rate: 1.5) == nil)
        #expect(PlayerCommand.playbackRateScript(id: "com.spotify.client", rate: 1.25) == nil)
    }
}
