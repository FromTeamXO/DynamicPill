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

extension PlaybackTests {
    private func sampleArt() throws -> Data {
        let image = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        return try #require(image.tiffRepresentation)
    }

    @Test func repeatedTrackKeepsArtworkThroughIncompleteUpdates() throws {
        let media = MediaRemoteController(observeSystem: false)
        var track = MusicSnapshot(title: "Loop", artist: "Band", album: "Record", duration: 120,
                                  position: 119, playing: true, date: Date(), art: try sampleArt())
        media.receiveMusicSnapshot(.track(track))
        let art = try #require(media.state.artwork)
        media.receiveMusicEvent(status: "Playing", title: "Loop", artist: "", duration: 120)
        #expect(media.state.artwork === art)
        media.receiveMusicSnapshot(.stopped)
        media.receiveMusicEvent(status: "Playing", title: "Loop", artist: "Band", duration: 120)
        #expect(media.state.artwork === art)
        track = MusicSnapshot(title: "Loop", artist: "Band", album: "Record", duration: 120, position: 0, playing: true, date: Date())
        track.art = Data()
        media.receiveMusicSnapshot(.track(track))
        #expect(media.state.artwork === art)
        #expect(media.state.elapsedTime < 1)
        music(media)
        #expect(media.state.artwork == nil)
        media.receiveMusicSnapshot(.track(track))
        #expect(media.state.artwork === art)
    }

    @Test func missingCoverRetriesAndDifferentAlbumsStaySeparate() throws {
        var covers = MusicCovers()
        let now = Date()
        let key = MusicCovers.Key(title: "Song", artist: "Band", album: "Original")
        #expect(covers.resolve(key, data: nil, now: now) == nil)
        #expect(covers.skipReads(at: now).contains(key))
        #expect(!covers.skipReads(at: now.addingTimeInterval(2)).contains(key))
        let entry = try #require(covers.resolve(key, data: try sampleArt()))
        #expect(covers.skipReads(at: now.addingTimeInterval(60)).contains(key))
        let live = MusicCovers.Key(title: "Song", artist: "Band", album: "Live")
        #expect(covers.lookup(live) == nil)
        _ = covers.resolve(live, data: try sampleArt())
        #expect(covers.lookup(.init(title: "Song", artist: "Band", album: "")) == nil)
        #expect(covers.lookup(key)?.image === entry.image)
    }

    @Test func remoteCoverSurvivesMusicPoll() throws {
        let media = MediaRemoteController(observeSystem: false)
        music(media)
        media.handleMediaRemoteUpdate(bundleID: PlaybackDeck.music, appName: "Music", playing: true,
            info: ["kMRMediaRemoteNowPlayingInfoTitle": "After the Rain",
                   "kMRMediaRemoteNowPlayingInfoArtist": "Violet Harbor",
                   "kMRMediaRemoteNowPlayingInfoArtworkData": try sampleArt()])
        let cover = try #require(media.state.artwork)
        music(media)
        #expect(media.state.artwork === cover)
    }

    @Test func panelRevealReversesAndRespectsReduceMotion() {
        let reveal = PanelReveal()
        reveal.align(center: 280, frame: CGRect(x: 40, y: 0, width: 300, height: 160))
        #expect(reveal.anchor == UnitPoint(x: 0.8, y: 0))
        reveal.begin(open: true, animated: true, now: 0)
        reveal.advance(at: 0.08)
        let partial = reveal.progress
        #expect(partial > 0.5 && partial < 0.7)
        reveal.begin(open: false, animated: true, now: 0.08)
        #expect(reveal.progress == partial)
        reveal.advance(at: 0.18)
        #expect(reveal.progress > 0 && reveal.progress < partial)
        reveal.begin(open: true, animated: true, now: 0.18)
        reveal.advance(at: 0.7)
        #expect(reveal.progress == 1 && !reveal.running)
        reveal.begin(open: false, animated: false)
        #expect(reveal.progress == 0 && !reveal.running)
    }
}
