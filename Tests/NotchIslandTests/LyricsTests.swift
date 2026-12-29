import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct LyricsTests {
    @Test func parsesLRCWithMultiTimestampsOffsetAndInstrumentalGaps() {
        let raw = """
        [ar:Test Artist]
        [ti:Sample Song]
        [offset:500]
        [00:08.00]First line
        [00:12.50][00:30.250]Repeated chorus
        [00:22.00]
        [00:27.00]After break
        """

        let lines = LRCParser.parse(raw, trackDuration: 45)
        // Offset +500ms shifts timestamps 0.5s earlier.
        #expect(lines.first?.isInstrumental == true)
        #expect(lines.first?.time == 0)

        let texts = lines.filter { !$0.isInstrumental }.map(\.text)
        #expect(texts == ["First line", "Repeated chorus", "After break", "Repeated chorus"])

        let firstVocal = lines.first { $0.text == "First line" }!
        #expect(abs(firstVocal.time - 7.5) < 0.01)

        let repeated = lines.filter { $0.text == "Repeated chorus" }
        #expect(repeated.count == 2)
        #expect(abs(repeated[0].time - 12.0) < 0.01)
        #expect(abs(repeated[1].time - 29.75) < 0.01)

        // Interlude instrumental dot should appear between 12.0s and 26.5s.
        let interludes = lines.filter { $0.isInstrumental && $0.time > 12.0 && $0.time < 26.5 }
        #expect(interludes.count == 1)

        // Outro instrumental dot since duration (45) - last vocal (29.75) >= 10s.
        #expect(lines.last?.isInstrumental == true)
    }

    @Test func activeLineTracksPlaybackSeekingAndReset() {
        let lines = [
            LyricLine(id: "0", time: 5.0, text: "Line A"),
            LyricLine(id: "1", time: 12.0, text: "Line B"),
            LyricLine(id: "2", time: 20.0, text: "Line C"),
        ]

        #expect(LRCParser.activeLineIndex(in: [], at: 10) == nil)
        #expect(LRCParser.activeLineIndex(in: lines, at: 1.0) == nil)
        #expect(LRCParser.activeLineIndex(in: lines, at: 5.0) == 0)
        #expect(LRCParser.activeLineIndex(in: lines, at: 11.95) == 1) // 0.08s lead
        #expect(LRCParser.activeLineIndex(in: lines, at: 24.0) == 2)
        #expect(LRCParser.activeLineIndex(in: lines, at: 6.5) == 0) // seek back
    }

    @Test func cacheRoundTripAndTTL() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = LyricsCache(directory: tempDir, positiveTTL: 60, negativeTTL: 30)
        let key = LyricsTrackKey(title: "Midnight", artist: "Aurora", album: "Night", duration: 184.4)
        let sample = LyricsTrack(
            trackName: "Midnight",
            artistName: "Aurora",
            albumName: "Night",
            duration: 184,
            syncedLines: [LyricLine(id: "0-0-txt", time: 2.0, text: "Hello")],
            plainLyrics: "Hello",
            instrumental: false
        )

        if case .miss = cache.lookup(for: key) {
            // expected
        } else {
            Issue.record("Expected cache miss before store")
        }

        let start = Date()
        cache.store(sample, for: key, now: start)

        // New cache instance validates disk persistence.
        let reloaded = LyricsCache(directory: tempDir, positiveTTL: 60, negativeTTL: 30)
        if case let .hit(track) = reloaded.lookup(for: key, now: start.addingTimeInterval(10)) {
            #expect(track == sample)
        } else {
            Issue.record("Expected disk cache hit")
        }

        if case .miss = reloaded.lookup(for: key, now: start.addingTimeInterval(120)) {
            // expected after TTL expiry
        } else {
            Issue.record("Expected cache miss after TTL expiry")
        }

        // Negative hit caching
        let missKey = LyricsTrackKey(title: "Unknown", artist: "Nobody", album: "", duration: 100)
        cache.store(nil, for: missKey, now: start)
        if case let .hit(track) = reloaded.lookup(for: missKey, now: start.addingTimeInterval(5)) {
            #expect(track == nil)
        } else {
            Issue.record("Expected negative cache hit")
        }

        reloaded.remove(for: missKey)
        if case .miss = reloaded.lookup(for: missKey, now: start.addingTimeInterval(5)) {
            // expected after remove
        } else {
            Issue.record("Expected miss after remove")
        }
    }

    @Test func controllerLoadsCachedLyricsSeeksAndHandlesTrackSwitch() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsController-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = LyricsCache(directory: tempDir)
        let key = LyricsTrackKey(title: "After the Rain", artist: "Violet Harbor", album: "", duration: 242)
        let lines = [
            LyricLine(id: "0", time: 10, text: "First verse"),
            LyricLine(id: "1", time: 40, text: "Second verse"),
            LyricLine(id: "2", time: 100, text: "Bridge"),
        ]
        let track = LyricsTrack(
            trackName: "After the Rain",
            artistName: "Violet Harbor",
            albumName: "",
            duration: 242,
            syncedLines: lines,
            plainLyrics: nil,
            instrumental: false
        )
        cache.store(track, for: key)

        let media = MediaRemoteController(observeSystem: false)
        let controller = LyricsController(media: media, cache: cache)

        media.handleMediaRemoteUpdate(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "After the Rain",
                "kMRMediaRemoteNowPlayingInfoArtist": "Violet Harbor",
                "kMRMediaRemoteNowPlayingInfoDuration": 242.0,
                "kMRMediaRemoteNowPlayingInfoElapsedTime": 45.0,
            ]
        )

        #expect(controller.phase == .loaded(track))
        #expect(controller.activeIndex == 1)
        #expect(media.canControl)

        controller.seek(to: lines[2])
        #expect(controller.activeIndex == 2)
        #expect(media.state.elapsedTime == 100)

        media.handleMediaRemoteUpdate(bundleID: "com.apple.Safari", appName: "Safari", playing: false, info: [:])
        #expect(controller.phase == .idle)
        #expect(controller.activeIndex == nil)
    }
}

@Test func lyricsProviderSmokeTest() async throws {
    guard ProcessInfo.processInfo.environment["TEST_LRCLIB"] == "1" else { return }
    let track = try await LRCLIBClient().fetch(title: "Chains", artist: "Nick Jonas", album: "Nick Jonas", duration: 203)
    #expect(track?.isSynced == true)
}

private final class LyricsStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let exact = url.lastPathComponent == "get"
        let plain = url.absoluteString.contains("Acoustic")
        let success = plain == exact
        let body = exact ? #"{"plainLyrics":"Sample"}"# : #"[{"syncedLyrics":"[00:01]Sample"}]"#
        let response = HTTPURLResponse(url: url, statusCode: success ? 200 : 503, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@Test func lyricsRecoverFromProviderErrors() async throws {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [LyricsStub.self]
    let client = LRCLIBClient(session: URLSession(configuration: config))
    let timed = try await client.fetch(title: "Song", artist: "Artist", album: "", duration: 120)
    #expect(timed?.isSynced == true)
    let plain = try await client.fetch(title: "Acoustic", artist: "Artist", album: "", duration: 120)
    #expect(plain?.plainLyrics == "Sample")
    let terms = LRCLIBClient.searchTerms(title: "Song (Live) [feat. Guest]", artist: "Artist & Guest")
    #expect(terms.0 == "Song (Live)")
    #expect(terms.1 == "Artist")
    #expect(ActivityTab.allCases == [.music, .fileTray])
}

@MainActor
@Test func lyricsReverseAtCurrentHeight() {
    let lyrics = LyricsController(media: MediaRemoteController(observeSystem: false))
    lyrics.isPanelOpen = true
    lyrics.advanceDrawer(seconds: 0.1)
    let first = lyrics.drawerProgress
    lyrics.advanceDrawer(seconds: 0.1)
    #expect(lyrics.drawerProgress > first)
    lyrics.isPanelOpen = false
    lyrics.advanceDrawer(seconds: 0.1)
    #expect(abs(lyrics.drawerProgress - first) < 0.00001)
    lyrics.advanceDrawer(seconds: 0.2)
    #expect(lyrics.drawerProgress == 0 && !lyrics.drawerMoving)
    lyrics.isPanelOpen = true
    lyrics.advanceDrawer(seconds: 0, finish: true)
    #expect(lyrics.drawerProgress == 1 && !lyrics.drawerMoving)
}
