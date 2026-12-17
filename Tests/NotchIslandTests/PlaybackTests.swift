import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

@MainActor
struct PlaybackTests {
    private func music(_ media: MediaRemoteController, playing: Bool = true) {
        media.receiveMusicSnapshot(.track(MusicSnapshot(title: "After the Rain", artist: "Violet Harbor",
            album: "", duration: 242, position: 96, playing: playing, date: Date())))
    }

    private func browser(_ media: MediaRemoteController, playing: Bool = true) {
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: playing,
            info: ["kMRMediaRemoteNowPlayingInfoTitle": "Coastline Radio",
                   "kMRMediaRemoteNowPlayingInfoArtist": "Live Stream"])
    }

    @Test func pausedMusicYieldsAndCannotStealFocus() {
        let media = MediaRemoteController(observeSystem: false)
        music(media, playing: false)
        browser(media)
        music(media, playing: false)
        #expect(media.state.sourceAppName == "Safari")
        #expect(media.otherPlayers.isEmpty)
        #expect(media.canControl)
        media.receiveMusicSnapshot(.stopped)
        #expect(media.state.title == "Coastline Radio")
    }

    @Test func threePlayersSelectionPauseAndStop() {
        let media = MediaRemoteController(observeSystem: false)
        music(media)
        browser(media)
        media.playerEvent(id: PlaybackDeck.spotify, name: "Spotify", status: "Playing",
                          title: "Echo Chamber", artist: "Skyline", duration: 152)
        #expect(media.otherPlayers.count == 2)
        #expect(!media.canControl)
        media.selectPlayer("com.apple.Safari")
        for _ in 0..<3 { music(media); browser(media) }
        #expect(media.state.title == "Coastline Radio")
        #expect(media.canControl)
        #expect(media.otherPlayers.map(\.sourceAppName) == ["Spotify", "Music"])
        browser(media, playing: false)
        #expect(media.state.sourceAppName == "Spotify")
        media.playerEvent(id: PlaybackDeck.spotify, name: "Spotify", status: "Stopped",
                          title: "", artist: "", duration: 0)
        #expect(media.state.title == "After the Rain")
        #expect(media.otherPlayers.isEmpty)
        #expect(media.state.elapsedTime >= 96)
    }

    @Test func noDuplicateMusicAndNoCrossAppSeek() {
        let media = MediaRemoteController(observeSystem: false)
        music(media)
        media.handleMediaRemoteUpdate(bundleID: PlaybackDeck.music, appName: "Music", playing: true,
            info: ["kMRMediaRemoteNowPlayingInfoTitle": "After the Rain"])
        #expect(media.otherPlayers.isEmpty)
        browser(media)
        media.beginScrubbing()
        browser(media, playing: false)
        media.endScrubbing(progress: 0.9)
        #expect(media.state.sourceBundleID == PlaybackDeck.music)
        #expect(media.state.elapsedTime < 100)
    }

    @Test func cardsFitPreviewAndPill() throws {
        let media = MediaRemoteController(observeSystem: false)
        music(media)
        browser(media)
        let model = ActivityModel(defaults: nil, media: media)
        #expect(model.compact.playerCount == 2)
        let host = NSHostingView(rootView: MusicPreview(media: media, levels: MusicLevels())
            .padding(16).background(Color(red: 0.21, green: 0.36, blue: 0.49)))
        let size = host.fittingSize
        #expect(size.width == 320 && size.height < 300)
        if let path = ProcessInfo.processInfo.environment["CARDS_PREVIEW"] {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
}

extension PlaybackTests {
    @Test func outputOnlyFallbackAndSelection() {
        var deck = PlaybackDeck()
        var song = NowPlayingState(title: "Song", sourceBundleID: PlaybackDeck.music, isPlaying: true)
        let player = NowPlayingState(title: "VLC", sourceBundleID: "org.videolan.vlc", isPlaying: true)
        deck.update(song)
        deck.update(player, outputOnly: true)
        #expect(deck.front == PlaybackDeck.music)
        #expect(deck.others.first?.title == "VLC")
        deck.select(player.sourceBundleID)
        #expect(deck.front == player.sourceBundleID)
        deck.remove(player.sourceBundleID)
        #expect(deck.front == PlaybackDeck.music)
        song.isPlaying = false
        deck.update(song)
        deck.update(player, outputOnly: true)
        #expect(deck.front == player.sourceBundleID)
    }

    @Test func delayedMusicAndAnonymousMetadata() {
        let media = MediaRemoteController(observeSystem: false)
        let info = ["kMRMediaRemoteNowPlayingInfoTitle": "After the Rain",
                    "kMRMediaRemoteNowPlayingInfoArtist": "Violet Harbor"]
        media.handleMediaRemoteUpdate(bundleID: "", appName: "", playing: true, info: info)
        music(media)
        #expect(media.otherPlayers.isEmpty)
        browser(media)
        music(media, playing: false)
        media.handleMediaRemoteUpdate(bundleID: PlaybackDeck.music, appName: "Music", playing: true, info: info)
        #expect(!media.musicActive || !media.state.isPlaying)
        #expect(media.otherPlayers.isEmpty)
    }
}

extension PlaybackTests {
    @Test func cycleCardsAndResume() {
        var deck = PlaybackDeck()
        for id in ["a","b","c"] {
            deck.update(NowPlayingState(title: id, sourceBundleID: id, isPlaying: true))
        }
        deck.cycle(forward: true)
        #expect(deck.front == "b")
        deck.cycle(forward: false)
        #expect(deck.front == "c")
        deck.cycle(forward: false)
        #expect(deck.front == "a")
        deck.hold("a")
        deck.update(NowPlayingState(title: "a", sourceBundleID: "a", isPlaying: false))
        #expect(deck.front == "c")
        deck.cycle(forward: false)
        #expect(deck.front == "a")
        deck.update(NowPlayingState(title: "a", sourceBundleID: "a", isPlaying: true))
        #expect(deck.held == nil)
    }
}
