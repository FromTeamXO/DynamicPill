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

    @Test func nonFiniteMediaRemoteValuesSanitizedToZero() {
        let media = MediaRemoteController(observeSystem: false)
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: false,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Bad Numbers",
                "kMRMediaRemoteNowPlayingInfoDuration": Double.nan,
                "kMRMediaRemoteNowPlayingInfoElapsedTime": Double.infinity,
                "kMRMediaRemoteNowPlayingInfoPlaybackRate": Double.infinity
            ])
        #expect(media.state.duration == 0)
        #expect(media.state.elapsedTime == 0)
        #expect(media.state.playbackRate == 0)
        #expect(!media.state.isPlaying)
        #expect(media.state.progress == 0)
        #expect(media.state.remainingTime == 0)

        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: false,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Negative Numbers",
                "kMRMediaRemoteNowPlayingInfoDuration": -42.0,
                "kMRMediaRemoteNowPlayingInfoElapsedTime": -5.0,
                "kMRMediaRemoteNowPlayingInfoPlaybackRate": -1.5
            ])
        #expect(media.state.duration == 0)
        #expect(media.state.elapsedTime == 0)
        #expect(media.state.playbackRate == 0)

        media.playerEvent(id: PlaybackDeck.spotify, name: "Spotify", status: "Playing",
                          title: "Bad Event", artist: "Artist", duration: .nan)
        #expect(media.state.duration == 0)
        media.playerEvent(id: PlaybackDeck.spotify, name: "Spotify", status: "Playing",
                          title: "Inf Event", artist: "Artist", duration: .infinity)
        #expect(media.state.duration == 0)

        media.receiveExternalMedia(title: "Ext", bundleID: "org.videolan.vlc", appName: "VLC",
                                   duration: .infinity, playing: true)
        #expect(media.state.duration == 0)
        media.seek(to: .nan)
        #expect(media.state.elapsedTime == 0)
        media.seek(to: .infinity)
        #expect(media.state.elapsedTime == 0)

        let direct = NowPlayingState(title: "Direct", duration: .nan, elapsedTime: .infinity)
        #expect(direct.progress == 0)
    }

    @Test func corruptNonMusicArtworkRejectedAndCleared() throws {
        let media = MediaRemoteController(observeSystem: false)
        let corrupt = Data([0xDE, 0xAD, 0xBE, 0xEF])
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Track A",
                "kMRMediaRemoteNowPlayingInfoArtworkData": corrupt
            ])
        #expect(media.state.artwork == nil)
        #expect(media.remoteArt == nil)
        #expect(media.remoteArtID.isEmpty)

        let valid = try sampleArt()
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Track A",
                "kMRMediaRemoteNowPlayingInfoArtworkData": valid
            ])
        let decoded = try #require(media.state.artwork)
        #expect(media.remoteArt == valid)
        #expect(media.remoteArtID == "com.apple.Safari")

        // Corrupt bytes for the same track preserve the decoded image.
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Track A",
                "kMRMediaRemoteNowPlayingInfoArtworkData": corrupt
            ])
        #expect(media.state.artwork === decoded)
        #expect(media.remoteArt == valid)

        // Switching to a new track with corrupt bytes clears stale remoteArt.
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Track B",
                "kMRMediaRemoteNowPlayingInfoArtworkData": corrupt
            ])
        #expect(media.state.artwork == nil)
        #expect(media.remoteArt == nil)
        #expect(media.remoteArtID.isEmpty)

        // Pausing clears raw remoteArt while retaining decoded artwork on state.
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Track C",
                "kMRMediaRemoteNowPlayingInfoArtworkData": valid
            ])
        let trackCArt = try #require(media.state.artwork)
        #expect(media.remoteArt == valid)
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: false,
            info: ["kMRMediaRemoteNowPlayingInfoTitle": "Track C"])
        #expect(media.state.artwork === trackCArt)
        #expect(media.remoteArt == nil)
        #expect(media.remoteArtID.isEmpty)

        // Corrupt bytes from a different bundle clear stale remoteArt.
        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Track D",
                "kMRMediaRemoteNowPlayingInfoArtworkData": valid
            ])
        #expect(media.remoteArtID == "com.apple.Safari")
        media.handleMediaRemoteUpdate(bundleID: "com.google.Chrome", appName: "Chrome", playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Chrome Track",
                "kMRMediaRemoteNowPlayingInfoArtworkData": corrupt
            ])
        #expect(media.remoteArt == nil)
        #expect(media.remoteArtID.isEmpty)
    }

    @Test func playerCommandParseErrorCodeEdgeCases() {
        #expect(PlayerCommand.parseErrorCode(from: "execution error: Not authorized to send Apple events to Safari. (-1743)") == -1743)
        #expect(PlayerCommand.parseErrorCode(from: "execution error: Not authorized (-1743)  \n") == -1743)
        #expect(PlayerCommand.parseErrorCode(from: "execution error: Safari got an error: Can't get window 1. (8)") == 8)
        #expect(PlayerCommand.parseErrorCode(from: "(-600)") == -600)
        #expect(PlayerCommand.parseErrorCode(from: "execution error: something (not a number)") == -1)
        #expect(PlayerCommand.parseErrorCode(from: "execution error: something (-1743) (extra text)") == -1)
        #expect(PlayerCommand.parseErrorCode(from: "execution error: something ()") == -1)
        #expect(PlayerCommand.parseErrorCode(from: "execution error: something (999999999999999999)") == -1)
        #expect(PlayerCommand.parseErrorCode(from: "error (code -1743)") == -1)
        #expect(PlayerCommand.parseErrorCode(from: "") == -1)
    }

    @Test func playerCommandScriptsGuardNotRunningAndEmptySrc() throws {
        for pause in [true, false] {
            let spotify = try #require(PlayerCommand.script(id: "com.spotify.client", pause: pause))
            #expect(spotify.contains(#"if application id "com.spotify.client" is not running then return false"#))
            let vlc = try #require(PlayerCommand.script(id: "org.videolan.vlc", pause: pause))
            #expect(vlc.contains(#"if application id "org.videolan.vlc" is not running then return false"#))
            for browser in ["com.apple.Safari", "com.google.Chrome"] {
                let script = try #require(PlayerCommand.script(id: browser, pause: pause))
                #expect(script.contains(#"if application id "\#(browser)" is not running then return false"#))
                #expect(script.contains("Boolean(v.__dynamicPillPausedSource)"))
                if pause {
                    #expect(script.contains("!m[0].currentSrc"))
                }
            }
        }
        #expect(PlayerCommand.script(id: "com.example.unknown", pause: true) == nil)
    }
}

extension PlaybackTests {
    @Test func transportTargetsSelectedPlayerWithoutSystemFocus() throws {
        let media = MediaRemoteController(observeSystem: false)
        #expect(media.idle)
        browser(media)
        media.playerEvent(id: PlaybackDeck.spotify, name: "Spotify", status: "Playing",
                          title: "Fixture", artist: "Artist", duration: 210)
        #expect(!media.canControl && media.canTransport && !media.idle)
        media.seek(to: 45)
        #expect(media.state.elapsedTime == 45)
        media.selectPlayer("com.apple.Safari")
        #expect(media.state.elapsedTime < 45)
        for id in [PlaybackDeck.spotify, "org.videolan.vlc", "com.apple.Safari", "com.google.Chrome"] {
            for command in [PlayerCommand.Transport.previous, .next, .jump(-10), .jump(10), .seek(70)] {
                let script = try #require(PlayerCommand.transport(command, id: id))
                #expect(script.contains(id))
                #expect(!script.contains("com.apple.Music"))
            }
        }
        #expect(PlayerCommand.transport(.seek(.nan), id: PlaybackDeck.spotify) == nil)
        #expect(PlayerCommand.transport(.next, id: "unknown") == nil)
    }

    @Test func browserNeedsPlaybackEvidence() {
        let media = MediaRemoteController(observeSystem: false)
        let id = "com.apple.Safari"
        media.handleMediaRemoteUpdate(bundleID: id, appName: "Safari", playing: false,
            info: ["kMRMediaRemoteNowPlayingInfoTitle": "Inactive tab",
                   "kMRMediaRemoteNowPlayingInfoPlaybackRate": 1.0])
        #expect(!media.state.hasMedia && media.idle)
        let stopped = PlayerCommand.Timing(position: 0, duration: 0, playing: false)
        media.applyTiming(stopped, id: id, name: "Safari")
        #expect(!media.state.hasMedia)
        media.applyTiming(.init(position: 32, duration: 125, playing: true), id: id, name: "Safari")
        #expect(media.state.isPlaying && media.canTransport && !media.idle)
        #expect(media.state.duration == 125)
        media.applyTiming(stopped, id: id, name: "Safari")
        #expect(!media.state.hasMedia && media.idle)
    }
}

extension PlaybackTests {
    @Test func temporaryAlbumCoverDoesNotBlockActualArtwork() throws {
        let media = MediaRemoteController(observeSystem: false)
        var a = MusicSnapshot(title:"A", artist:"Band", album:"Record", duration:180,
                              position:0, playing:true, date:Date())
        media.receiveMusicSnapshot(.track(a))
        let b = MusicSnapshot(title:"B", artist:"Band", album:"Record", duration:190,
                              position:0, playing:true, date:Date(), art:try sampleArt())
        media.receiveMusicSnapshot(.track(b))
        let sibling = try #require(media.state.artwork)
        media.receiveMusicSnapshot(.track(a))
        #expect(media.state.artwork === sibling)
        a.art = try sampleArt()
        media.receiveMusicSnapshot(.track(a))
        #expect(media.state.artwork != nil && media.state.artwork !== sibling)
    }

    @Test func retryOnReturnDoesNotCacheFailures() {
        var covers = MusicCovers()
        let key = MusicCovers.Key(title:"A",artist:"Band",album:"Record")
        let now = Date()
        _ = covers.resolve(key,data:nil,now:now)
        covers.retryOnReturn(to:key)
        #expect(!covers.skipReads(at:now).contains(key))
        #expect(MusicSnapshot.decodeArtwork("«data tdta89504e47»") == Data([137,80,78,71]))
        #expect(MusicSnapshot.decodeArtwork("«data tdtaZZ»") == nil)
    }
}

extension PlaybackTests {
    @Test func albumFallbackRequiresBothArtistAndAlbum() throws {
        var covers = MusicCovers()
        let key = MusicCovers.Key(title:"A",artist:"Band",album:"Record")
        let cover = try #require(covers.resolve(key,data:try sampleArt()))
        #expect(covers.albumFallback(.init(title:"B",artist:"Band",album:"Record"))?.image === cover.image)
        #expect(covers.albumFallback(.init(title:"B",artist:"Other",album:"Record")) == nil)
        #expect(covers.albumFallback(.init(title:"B",artist:"Band",album:"Live")) == nil)
        #expect(covers.albumFallback(.init(title:"B",artist:"",album:"Record")) == nil)
    }
}
