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

    @Test("PlayerCommand.hostOnly strips path, query, fragment, and rejects invalid URLs")
    func hostOnlyStripsPathAndQuery() {
        #expect(PlayerCommand.hostOnly(from: "https://www.youtube.com/watch?v=abc&token=secret#t=10") == "www.youtube.com")
        #expect(PlayerCommand.hostOnly(from: "https://x.com/user/status/123") == "x.com")
        #expect(PlayerCommand.hostOnly(from: "") == nil)
        #expect(PlayerCommand.hostOnly(from: "not a url") == nil)
        #expect(PlayerCommand.hostOnly(from: "/local/path/only") == nil)
    }

    @Test("MediaPlatformTheme.detect matches all platforms by host even with empty title")
    func detectByHostMatchesAllPlatforms() {
        let safari = "com.apple.Safari"
        let cases: [(host: String, expectedID: String)] = [
            ("music.youtube.com", "youtube_music"),
            ("www.youtube.com", "youtube"),
            ("youtu.be", "youtube"),
            ("x.com", "x"),
            ("twitter.com", "x"),
            ("www.facebook.com", "facebook"),
            ("fb.watch", "facebook"),
            ("www.instagram.com", "instagram"),
            ("www.linkedin.com", "linkedin"),
            ("www.reddit.com", "reddit"),
            ("www.twitch.tv", "twitch"),
            ("www.tiktok.com", "tiktok"),
            ("www.netflix.com", "netflix"),
            ("vimeo.com", "vimeo"),
            ("discord.com", "discord"),
            ("www.primevideo.com", "prime_video"),
            ("www.hotstar.com", "hotstar"),
        ]
        for entry in cases {
            let detected = MediaPlatformTheme.detect(
                bundleID: safari,
                appName: "Safari",
                title: "",
                artist: "",
                album: "",
                host: entry.host
            )
            #expect(detected?.id == entry.expectedID, "Expected \(entry.expectedID) for host \(entry.host), got \(detected?.id ?? "nil")")
        }
    }

    @Test("PlayerCommand.friendlyErrorMessage reports JS-from-Apple-Events guidance")
    func friendlyErrorMessages() {
        let chromeMsg = PlayerCommand.friendlyErrorMessage(code: 12, id: "com.google.Chrome")
        #expect(chromeMsg.contains("Allow JavaScript from Apple Events"))

        let safariMsg = PlayerCommand.friendlyErrorMessage(code: 8, id: "com.apple.Safari")
        #expect(safariMsg.contains("Allow JavaScript from Apple Events"))
    }

    @Test("PlaybackDeck includes paused background players and switches cleanly")
    func playbackDeckIncludesPausedBackgroundPlayers() {
        var deck = PlaybackDeck()

        var musicState = NowPlayingState()
        musicState.sourceBundleID = PlaybackDeck.music
        musicState.sourceAppName = "Music"
        musicState.title = "Track One"
        musicState.artist = "Artist"
        musicState.isPlaying = false

        var chromeState = NowPlayingState()
        chromeState.sourceBundleID = "com.google.Chrome"
        chromeState.sourceAppName = "Google Chrome"
        chromeState.title = "Tutorial - YouTube"
        chromeState.isPlaying = true

        deck.update(musicState)
        deck.update(chromeState)

        #expect(deck.front == "com.google.Chrome")
        #expect(deck.backgroundSessions.contains { $0.sourceBundleID == PlaybackDeck.music })

        deck.selectSession(PlaybackDeck.music)
        #expect(deck.front == PlaybackDeck.music)
        #expect(deck.sessions["com.google.Chrome"] != nil)
        #expect(deck.backgroundSessions.contains { $0.sourceBundleID == "com.google.Chrome" })
    }

    @Test("Browser error messages never hardcode YouTube")
    func browserErrorNeverMentionsYouTubePlaylist() {
        let msg = PlayerCommand.friendlyErrorMessage(code: -600, id: "com.google.Chrome")
        #expect(!msg.localizedCaseInsensitiveContains("youtube"))
    }
}
