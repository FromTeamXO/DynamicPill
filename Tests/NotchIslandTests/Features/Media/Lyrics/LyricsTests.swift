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

    @Test func cachePrunesExpiredThenOldestByMaxEntries() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsPruneEntries-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let cache = LyricsCache(
            directory: tempDir,
            positiveTTL: 100,
            negativeTTL: 50,
            maxEntries: 2,
            maxBytes: 1_000_000,
            pruneInterval: 3600,
            pruneStoreThreshold: 100
        )

        func makeTrack(_ name: String) -> LyricsTrack {
            LyricsTrack(
                trackName: name,
                artistName: "Artist",
                albumName: "Album",
                duration: 180,
                syncedLines: [LyricLine(id: "0", time: 1.0, text: name)],
                plainLyrics: name,
                instrumental: false
            )
        }

        let expiredKey = LyricsTrackKey(title: "Expired", artist: "Artist", album: "Album", duration: 180)
        let oldestKey = LyricsTrackKey(title: "Oldest", artist: "Artist", album: "Album", duration: 180)
        let middleKey = LyricsTrackKey(title: "Middle", artist: "Artist", album: "Album", duration: 180)
        let newestKey = LyricsTrackKey(title: "Newest", artist: "Artist", album: "Album", duration: 180)

        // Write expired entry at base, plus 3 fresh entries with explicit staggered times.
        cache.store(makeTrack("Expired"), for: expiredKey, now: base)
        cache.store(makeTrack("Oldest"), for: oldestKey, now: base.addingTimeInterval(110))
        cache.store(makeTrack("Middle"), for: middleKey, now: base.addingTimeInterval(120))
        cache.store(makeTrack("Newest"), for: newestKey, now: base.addingTimeInterval(130))

        // Opportunistic pruning on store already enforced maxEntries; explicit prune(now:) is idempotent.
        let beforeExplicitPrune = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(beforeExplicitPrune.count == 2)

        // At base + 140: Expired is past TTL (140 >= 100), so it is dropped first,
        // then Oldest is evicted so only Middle and Newest remain (maxEntries == 2).
        let now = base.addingTimeInterval(140)
        cache.prune(now: now)

        let reloaded = LyricsCache(directory: tempDir, positiveTTL: 100, negativeTTL: 50, maxEntries: 2)
        if case .miss = reloaded.lookup(for: expiredKey, now: now) {} else {
            Issue.record("Expected expired entry to be pruned")
        }
        if case .miss = reloaded.lookup(for: oldestKey, now: now) {} else {
            Issue.record("Expected oldest entry to be evicted by maxEntries")
        }
        if case let .hit(midTrack) = reloaded.lookup(for: middleKey, now: now) {
            #expect(midTrack?.trackName == "Middle")
        } else {
            Issue.record("Expected middle entry to remain")
        }
        if case let .hit(newTrack) = reloaded.lookup(for: newestKey, now: now) {
            #expect(newTrack?.trackName == "Newest")
        } else {
            Issue.record("Expected newest entry to remain")
        }

        let files = try FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(files.count == 2)
    }

    @Test func cachePrunesByMaxBytesUsingModificationDate() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsPruneBytes-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let payload = String(repeating: "a", count: 400)
        func makeTrack(_ name: String) -> LyricsTrack {
            LyricsTrack(
                trackName: name,
                artistName: "Artist",
                albumName: "Album",
                duration: 200,
                syncedLines: [],
                plainLyrics: payload,
                instrumental: false
            )
        }

        let keyA = LyricsTrackKey(title: "A", artist: "Artist", album: "Album", duration: 200)
        let keyB = LyricsTrackKey(title: "B", artist: "Artist", album: "Album", duration: 200)
        let keyC = LyricsTrackKey(title: "C", artist: "Artist", album: "Album", duration: 200)

        // Seed three entries without triggering pruning yet.
        let seeder = LyricsCache(
            directory: tempDir,
            positiveTTL: 3600,
            negativeTTL: 3600,
            maxEntries: 100,
            maxBytes: 1_000_000
        )
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        seeder.store(makeTrack("A"), for: keyA, now: base)
        seeder.store(makeTrack("B"), for: keyB, now: base.addingTimeInterval(10))
        seeder.store(makeTrack("C"), for: keyC, now: base.addingTimeInterval(20))

        // Rewrite mtime so B is oldest-modified, then A, then C.
        let fm = FileManager.default
        let urlA = tempDir.appendingPathComponent(keyA.cacheFileName)
        let urlB = tempDir.appendingPathComponent(keyB.cacheFileName)
        let urlC = tempDir.appendingPathComponent(keyC.cacheFileName)
        let sizeA = try #require(try urlA.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let sizeC = try #require(try urlC.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        try fm.setAttributes([.modificationDate: base.addingTimeInterval(50)], ofItemAtPath: urlA.path)
        try fm.setAttributes([.modificationDate: base.addingTimeInterval(5)], ofItemAtPath: urlB.path)
        try fm.setAttributes([.modificationDate: base.addingTimeInterval(100)], ofItemAtPath: urlC.path)

        let maxBytes = sizeA + sizeC
        let bounded = LyricsCache(
            directory: tempDir,
            positiveTTL: 3600,
            negativeTTL: 3600,
            maxEntries: 100,
            maxBytes: maxBytes
        )
        bounded.prune(now: base.addingTimeInterval(120))

        if case .miss = bounded.lookup(for: keyB, now: base.addingTimeInterval(120)) {} else {
            Issue.record("Expected oldest-modified entry B to be evicted by maxBytes")
        }
        if case let .hit(trackA) = bounded.lookup(for: keyA, now: base.addingTimeInterval(120)) {
            #expect(trackA?.trackName == "A")
        } else {
            Issue.record("Expected entry A to remain")
        }
        if case let .hit(trackC) = bounded.lookup(for: keyC, now: base.addingTimeInterval(120)) {
            #expect(trackC?.trackName == "C")
        } else {
            Issue.record("Expected entry C to remain")
        }

        let remainingBytes = try fm.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: [.fileSizeKey])
            .filter { $0.pathExtension == "json" }
            .reduce(0) { sum, url in
                sum + ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        #expect(remainingBytes <= maxBytes)
    }

    @Test func cacheConcurrentLookupStoreRemoveSanity() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsConcurrent-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = LyricsCache(
            directory: tempDir,
            positiveTTL: 60,
            negativeTTL: 60,
            maxEntries: 8,
            maxBytes: 64 * 1024,
            pruneInterval: 0,
            pruneStoreThreshold: 5
        )
        let keys = (0..<6).map { idx in
            LyricsTrackKey(title: "Track \(idx)", artist: "Artist", album: "Album", duration: TimeInterval(180 + idx))
        }
        let tracks = keys.enumerated().map { idx, _ in
            LyricsTrack(
                trackName: "Track \(idx)",
                artistName: "Artist",
                albumName: "Album",
                duration: TimeInterval(180 + idx),
                syncedLines: [LyricLine(id: "0", time: 1, text: "Line \(idx)")],
                plainLyrics: "Line \(idx)",
                instrumental: false
            )
        }

        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for iter in 0..<40 {
                        let idx = (worker + iter) % keys.count
                        let key = keys[idx]
                        let now = Date()
                        switch iter % 4 {
                        case 0:
                            cache.store(tracks[idx], for: key, now: now)
                        case 1:
                            if case let .hit(hit) = cache.lookup(for: key, now: now), let hit {
                                #expect(hit.trackName == "Track \(idx)")
                            }
                        case 2:
                            cache.remove(for: key)
                        default:
                            cache.prune(now: now)
                        }
                    }
                }
            }
        }

        for key in keys {
            cache.remove(for: key)
        }
        for key in keys {
            if case .miss = cache.lookup(for: key) {} else {
                Issue.record("Expected miss after removing all keys")
            }
        }
    }

    @Test func cacheKnownDiskBytesDoesNotInflateOnOverwrites() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsOverwrite-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = LyricsCache(
            directory: tempDir,
            positiveTTL: 3600,
            negativeTTL: 3600,
            maxEntries: 100,
            maxBytes: 1_000_000,
            pruneInterval: 3600,
            pruneStoreThreshold: 100
        )
        let key = LyricsTrackKey(title: "Overwrite", artist: "Artist", album: "Album", duration: 180)
        let base = Date(timeIntervalSince1970: 1_700_000_000)

        for i in 0..<10 {
            let text = String(repeating: "x", count: i == 9 ? 10 : 500)
            let track = LyricsTrack(
                trackName: "Overwrite",
                artistName: "Artist",
                albumName: "Album",
                duration: 180,
                syncedLines: [],
                plainLyrics: text,
                instrumental: false
            )
            cache.store(track, for: key, now: base.addingTimeInterval(TimeInterval(i)))
        }

        let fileURL = tempDir.appendingPathComponent(key.cacheFileName)
        let actualSize = try #require(try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(cache.currentKnownDiskBytes == actualSize)
    }

    @Test func cacheMemoryStaysBoundedOnRepeatedDiskLookups() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsMemoryBound-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let seeder = LyricsCache(
            directory: tempDir,
            positiveTTL: 3600,
            negativeTTL: 3600,
            maxEntries: 50,
            maxBytes: 1_000_000,
            pruneInterval: 3600,
            pruneStoreThreshold: 100
        )
        let keys = (0..<12).map { idx in
            LyricsTrackKey(title: "Track \(idx)", artist: "Artist", album: "Album", duration: TimeInterval(100 + idx))
        }
        for (idx, key) in keys.enumerated() {
            let track = LyricsTrack(
                trackName: "Track \(idx)",
                artistName: "Artist",
                albumName: "Album",
                duration: TimeInterval(100 + idx),
                syncedLines: [],
                plainLyrics: "Line \(idx)",
                instrumental: false
            )
            seeder.store(track, for: key, now: base.addingTimeInterval(TimeInterval(idx)))
        }

        let bounded = LyricsCache(
            directory: tempDir,
            positiveTTL: 3600,
            negativeTTL: 3600,
            maxEntries: 3,
            maxBytes: 1_000_000
        )
        let lookupTime = base.addingTimeInterval(60)
        for key in keys {
            if case .hit = bounded.lookup(for: key, now: lookupTime) {
                #expect(bounded.currentMemoryCount <= 3)
            } else {
                Issue.record("Expected disk hit for \(key.title)")
            }
        }
        #expect(bounded.currentMemoryCount == 3)
    }

    @Test func trackKeyHandlesNonFiniteAndExtremeDurationsWithoutTrapping() {
        #expect(LyricsTrackKey(title: "A", artist: "B", album: "C", duration: .nan).roundedDuration == 0)
        #expect(LyricsTrackKey(title: "A", artist: "B", album: "C", duration: .infinity).roundedDuration == 0)
        #expect(LyricsTrackKey(title: "A", artist: "B", album: "C", duration: -.infinity).roundedDuration == 0)
        #expect(LyricsTrackKey(title: "A", artist: "B", album: "C", duration: -42).roundedDuration == 0)
        #expect(LyricsTrackKey(title: "A", artist: "B", album: "C", duration: .greatestFiniteMagnitude).roundedDuration == Int.max)

        let media = MediaRemoteController(observeSystem: false)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsNonFinite-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let controller = LyricsController(media: media, cache: LyricsCache(directory: tempDir))
        media.handleMediaRemoteUpdate(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Bad Duration",
                "kMRMediaRemoteNowPlayingInfoArtist": "Artist",
                "kMRMediaRemoteNowPlayingInfoDuration": Double.nan,
                "kMRMediaRemoteNowPlayingInfoElapsedTime": 0.0,
            ]
        )
        #expect(controller.currentTrackKey?.roundedDuration == 0)
    }

    @Test func zeroDurationMissIsNotNegativeCached() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPillLyricsZeroDuration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { request in
            if request.url?.path == "/api/search" {
                return .init(statusCode: 200, body: Data("[]".utf8))
            }
            return .init(statusCode: 404)
        }
        defer { cleanup() }

        let cache = LyricsCache(directory: tempDir)
        let media = MediaRemoteController(observeSystem: false)
        let controller = LyricsController(media: media, cache: cache, client: client)
        controller.isPanelOpen = true

        media.handleMediaRemoteUpdate(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Loading Meta",
                "kMRMediaRemoteNowPlayingInfoArtist": "Artist",
                "kMRMediaRemoteNowPlayingInfoDuration": 0.0,
                "kMRMediaRemoteNowPlayingInfoElapsedTime": 0.0,
            ]
        )

        for _ in 0..<500 {
            if controller.phase == .notFound { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(controller.phase == .notFound)
        let zeroKey = LyricsTrackKey(title: "Loading Meta", artist: "Artist", album: "", duration: 0)
        if case .miss = cache.lookup(for: zeroKey) {} else {
            Issue.record("Expected zero-duration miss not to be negative-cached")
        }

        media.handleMediaRemoteUpdate(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Loading Meta",
                "kMRMediaRemoteNowPlayingInfoArtist": "Artist",
                "kMRMediaRemoteNowPlayingInfoDuration": 180.0,
                "kMRMediaRemoteNowPlayingInfoElapsedTime": 0.0,
            ]
        )

        for _ in 0..<500 {
            if controller.phase == .notFound { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(controller.phase == .notFound)
        let positiveKey = LyricsTrackKey(title: "Loading Meta", artist: "Artist", album: "", duration: 180)
        if case let .hit(cached) = cache.lookup(for: positiveKey) {
            #expect(cached == nil)
        } else {
            Issue.record("Expected positive-duration miss to be negative-cached")
        }
    }
}

private final class MockLRCLIBURLProtocol: URLProtocol, @unchecked Sendable {
    struct StubResponse: Sendable {
        let statusCode: Int
        let headers: [String: String]
        let expectedContentLength: Int64
        let chunks: [Data]
        let waitForStopBeforeFirstChunk: TimeInterval
        let onChunkSent: (@Sendable (Int) -> Void)?
        let onStopped: (@Sendable () -> Void)?
        let responseURL: URL?
        let redirectURL: URL?

        init(
            statusCode: Int,
            headers: [String: String] = [:],
            body: Data = Data(),
            expectedContentLength: Int64? = nil,
            responseURL: URL? = nil,
            redirectURL: URL? = nil
        ) {
            self.statusCode = statusCode
            self.headers = headers
            self.expectedContentLength = expectedContentLength ?? Int64(body.count)
            self.chunks = body.isEmpty ? [] : [body]
            self.waitForStopBeforeFirstChunk = 0
            self.onChunkSent = nil
            self.onStopped = nil
            self.responseURL = responseURL
            self.redirectURL = redirectURL
        }

        init(
            statusCode: Int,
            headers: [String: String] = [:],
            expectedContentLength: Int64 = -1,
            chunks: [Data],
            waitForStopBeforeFirstChunk: TimeInterval = 0,
            onChunkSent: (@Sendable (Int) -> Void)? = nil,
            onStopped: (@Sendable () -> Void)? = nil,
            responseURL: URL? = nil,
            redirectURL: URL? = nil
        ) {
            self.statusCode = statusCode
            self.headers = headers
            self.expectedContentLength = expectedContentLength
            self.chunks = chunks
            self.waitForStopBeforeFirstChunk = waitForStopBeforeFirstChunk
            self.onChunkSent = onChunkSent
            self.onStopped = onStopped
            self.responseURL = responseURL
            self.redirectURL = redirectURL
        }
    }

    private final class Registry: @unchecked Sendable {
        private let lock = NSLock()
        private var handlers: [String: @Sendable (URLRequest) -> StubResponse] = [:]

        func register(host: String, handler: @escaping @Sendable (URLRequest) -> StubResponse) {
            lock.lock()
            handlers[host] = handler
            lock.unlock()
        }

        func unregister(host: String) {
            lock.lock()
            handlers.removeValue(forKey: host)
            lock.unlock()
        }

        func handler(for request: URLRequest) -> (@Sendable (URLRequest) -> StubResponse)? {
            guard let host = request.url?.host else { return nil }
            lock.lock()
            let handler = handlers[host]
            lock.unlock()
            return handler
        }
    }

    private static let registry = Registry()

    private let stateLock = NSLock()
    private var isStopped = false
    private let stoppedSemaphore = DispatchSemaphore(value: 0)
    private var onStopped: (@Sendable () -> Void)?

    static func registerHost(_ host: String, handler: @escaping @Sendable (URLRequest) -> StubResponse) -> () -> Void {
        registry.register(host: host, handler: handler)
        return { registry.unregister(host: host) }
    }

    static func makeClient(
        maxResponseBytes: Int = LRCLIBClient.defaultMaxResponseBytes,
        maxRetries: Int = LRCLIBClient.defaultMaxRetries,
        baseRetryDelay: TimeInterval = 0.01,
        maxRetryAfter: TimeInterval = 0.5,
        scheme: String = "https",
        urlCache: URLCache? = nil,
        requestCachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy,
        handler: @escaping @Sendable (URLRequest) -> StubResponse
    ) -> (client: LRCLIBClient, cleanup: () -> Void) {
        let host = "test-\(UUID().uuidString.lowercased()).lrclib.invalid"
        let baseURL = URL(string: "\(scheme)://\(host)")!
        return makeClient(
            baseURL: baseURL,
            maxResponseBytes: maxResponseBytes,
            maxRetries: maxRetries,
            baseRetryDelay: baseRetryDelay,
            maxRetryAfter: maxRetryAfter,
            urlCache: urlCache,
            requestCachePolicy: requestCachePolicy,
            handler: handler
        )
    }

    static func makeClient(
        baseURL: URL,
        maxResponseBytes: Int = LRCLIBClient.defaultMaxResponseBytes,
        maxRetries: Int = LRCLIBClient.defaultMaxRetries,
        baseRetryDelay: TimeInterval = 0.01,
        maxRetryAfter: TimeInterval = 0.5,
        urlCache: URLCache? = nil,
        requestCachePolicy: URLRequest.CachePolicy = .useProtocolCachePolicy,
        handler: @escaping @Sendable (URLRequest) -> StubResponse
    ) -> (client: LRCLIBClient, cleanup: () -> Void) {
        let host = baseURL.host!
        registry.register(host: host, handler: handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockLRCLIBURLProtocol.self]
        config.urlCache = urlCache
        config.requestCachePolicy = requestCachePolicy
        let session = URLSession(configuration: config)
        let client = LRCLIBClient(
            session: session,
            baseURL: baseURL,
            maxResponseBytes: maxResponseBytes,
            maxRetries: maxRetries,
            baseRetryDelay: baseRetryDelay,
            maxRetryAfter: maxRetryAfter
        )
        return (client, { registry.unregister(host: host) })
    }

    override class func canInit(with request: URLRequest) -> Bool {
        registry.handler(for: request) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.registry.handler(for: request),
              let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let stub = handler(request)
        stateLock.lock()
        onStopped = stub.onStopped
        stateLock.unlock()

        var headers = stub.headers
        if stub.expectedContentLength >= 0 && headers["Content-Length"] == nil {
            headers["Content-Length"] = String(stub.expectedContentLength)
        }
        if headers["Content-Type"] == nil {
            headers["Content-Type"] = "application/json"
        }

        guard let response = HTTPURLResponse(
            url: stub.responseURL ?? url,
            statusCode: stub.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        if let redirectURL = stub.redirectURL {
            var nextRequest = URLRequest(url: redirectURL)
            nextRequest.setValue(request.value(forHTTPHeaderField: "User-Agent"), forHTTPHeaderField: "User-Agent")
            client?.urlProtocol(self, wasRedirectedTo: nextRequest, redirectResponse: response)
            return
        }

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)

        if stub.chunks.isEmpty {
            client?.urlProtocolDidFinishLoading(self)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            if stub.waitForStopBeforeFirstChunk > 0 {
                _ = self.stoppedSemaphore.wait(timeout: .now() + stub.waitForStopBeforeFirstChunk)
            }
            for (index, chunk) in stub.chunks.enumerated() {
                if self.checkStopped() { return }
                self.client?.urlProtocol(self, didLoad: chunk)
                stub.onChunkSent?(index + 1)
                if index + 1 < stub.chunks.count {
                    Thread.sleep(forTimeInterval: 0.005)
                }
            }
            if self.checkStopped() { return }
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        let callback: (@Sendable () -> Void)?
        stateLock.lock()
        let firstStop = !isStopped
        isStopped = true
        callback = firstStop ? onStopped : nil
        stateLock.unlock()
        if firstStop {
            stoppedSemaphore.signal()
            callback?()
        }
    }

    private func checkStopped() -> Bool {
        stateLock.lock()
        let stopped = isStopped
        stateLock.unlock()
        return stopped
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() -> Int {
        lock.lock()
        value += 1
        let current = value
        lock.unlock()
        return current
    }

    func set(_ newValue: Int) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Int {
        lock.lock()
        let current = value
        lock.unlock()
        return current
    }
}

private final class LockedRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        items.append(request)
        lock.unlock()
    }

    func snapshot() -> [URLRequest] {
        lock.lock()
        let copy = items
        lock.unlock()
        return copy
    }
}

struct LRCLIBClientTests {
    @Test func rejectsInsecureHTTPURLWithoutSendingRequest() async {
        let count = LockedCounter()
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient(scheme: "http") { _ in
            _ = count.increment()
            return .init(statusCode: 200, body: Data("{}".utf8))
        }
        defer { cleanup() }

        await #expect(throws: LRCLIBClientError.insecureURL) {
            _ = try await client.fetch(title: "Song", artist: "Artist", album: "", duration: 180)
        }
        #expect(count.get() == 0)
    }

    @Test func exactMatch200ReturnsSyncedTrackAndSetsUserAgent() async throws {
        let requests = LockedRequests()
        let payload = """
        {
          "trackName": "Midnight",
          "artistName": "Aurora",
          "albumName": "Night",
          "duration": 180,
          "instrumental": false,
          "plainLyrics": "Hello",
          "syncedLyrics": "[00:02.00]Hello"
        }
        """
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { request in
            requests.append(request)
            return .init(statusCode: 200, body: Data(payload.utf8))
        }
        defer { cleanup() }

        let track = try await client.fetch(title: "Midnight", artist: "Aurora", album: "Night", duration: 180.4)
        #expect(track?.trackName == "Midnight")
        #expect(track?.isSynced == true)
        #expect(track?.syncedLines.first?.text == "Hello")

        let seen = requests.snapshot()
        #expect(seen.count == 1)
        #expect(seen[0].url?.path == "/api/get")
        #expect(seen[0].value(forHTTPHeaderField: "User-Agent") == LRCLIBClient.userAgent)
        let query = URLComponents(url: seen[0].url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "duration", value: "180")))
    }

    @Test func searchFallbackScoresSyncedCloseDurationHighest() async throws {
        let requests = LockedRequests()
        let searchPayload = """
        [
          {
            "trackName": "Empty",
            "artistName": "Artist",
            "duration": 200,
            "instrumental": false,
            "plainLyrics": "",
            "syncedLyrics": ""
          },
          {
            "trackName": "PlainClose",
            "artistName": "Artist",
            "duration": 200,
            "plainLyrics": "Plain text"
          },
          {
            "trackName": "SyncedFar",
            "artistName": "Artist",
            "duration": 260,
            "syncedLyrics": "[00:01.00]Far"
          },
          {
            "trackName": "SyncedClose",
            "artistName": "Artist",
            "duration": 201,
            "syncedLyrics": "[00:01.00]Close"
          },
          {
            "trackName": "InstrumentalClose",
            "artistName": "Artist",
            "duration": 200,
            "instrumental": true
          }
        ]
        """
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { request in
            requests.append(request)
            if request.url?.path == "/api/get" {
                return .init(statusCode: 404)
            }
            return .init(statusCode: 200, body: Data(searchPayload.utf8))
        }
        defer { cleanup() }

        let track = try await client.fetch(title: "Song", artist: "Artist", album: "Album", duration: 200)
        #expect(track?.trackName == "SyncedClose")
        #expect(track?.isSynced == true)
        #expect(requests.snapshot().map { $0.url?.path } == ["/api/get", "/api/search"])
    }

    @Test func plainExactFallbackDoesNotIssueDuplicateGetRequest() async throws {
        let requests = LockedRequests()
        let plainPayload = """
        {
          "trackName": "Plain Only",
          "artistName": "Artist",
          "duration": 150,
          "plainLyrics": "Just plain lyrics"
        }
        """
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { request in
            requests.append(request)
            if request.url?.path == "/api/get" {
                return .init(statusCode: 200, body: Data(plainPayload.utf8))
            }
            return .init(statusCode: 200, body: Data("[]".utf8))
        }
        defer { cleanup() }

        let track = try await client.fetch(title: "Plain Only", artist: "Artist", album: "", duration: 150)
        #expect(track?.plainLyrics == "Just plain lyrics")
        #expect(requests.snapshot().map { $0.url?.path } == ["/api/get", "/api/search"])
    }

    @Test func returnsNilOn404WithoutError() async throws {
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { _ in
            .init(statusCode: 404)
        }
        defer { cleanup() }

        let track = try await client.fetch(title: "Missing", artist: "Artist", album: "", duration: 180)
        #expect(track == nil)
    }

    @Test func retries429And5xxThenSucceeds() async throws {
        let attempts429 = LockedCounter()
        let okPayload = Data("""
        {
          "trackName": "Recovered",
          "artistName": "Artist",
          "duration": 120,
          "syncedLyrics": "[00:01.00]Back"
        }
        """.utf8)

        let (client429, cleanup429) = MockLRCLIBURLProtocol.makeClient(maxRetries: 2, baseRetryDelay: 0.01, maxRetryAfter: 0.2) { _ in
            let n = attempts429.increment()
            if n == 1 {
                return .init(statusCode: 429, headers: ["Retry-After": "0.02"])
            }
            return .init(statusCode: 200, body: okPayload)
        }
        defer { cleanup429() }

        let track429 = try await client429.fetch(title: "Recovered", artist: "Artist", album: "", duration: 120)
        #expect(track429?.trackName == "Recovered")
        #expect(attempts429.get() == 2)

        let attempts500 = LockedCounter()
        let (client500, cleanup500) = MockLRCLIBURLProtocol.makeClient(maxRetries: 2, baseRetryDelay: 0.01, maxRetryAfter: 0.2) { _ in
            let n = attempts500.increment()
            if n == 1 { return .init(statusCode: 500) }
            if n == 2 { return .init(statusCode: 503) }
            return .init(statusCode: 200, body: okPayload)
        }
        defer { cleanup500() }

        let track500 = try await client500.fetch(title: "Recovered", artist: "Artist", album: "", duration: 120)
        #expect(track500?.trackName == "Recovered")
        #expect(attempts500.get() == 3)
    }

    @Test func persistent500ThrowsAfterBoundedRetries() async {
        let attempts = LockedCounter()
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient(maxRetries: 2, baseRetryDelay: 0.01, maxRetryAfter: 0.1) { _ in
            _ = attempts.increment()
            return .init(statusCode: 500)
        }
        defer { cleanup() }

        await #expect(throws: LRCLIBClientError.httpStatus(500)) {
            _ = try await client.fetch(title: "Down", artist: "Artist", album: "", duration: 180)
        }
        #expect(attempts.get() == 3)
    }

    @Test func cancellationInterruptsRetryAfterSleepImmediately() async throws {
        let attempts = LockedCounter()
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient(maxRetries: 2, baseRetryDelay: 0.5, maxRetryAfter: 5.0) { _ in
            _ = attempts.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "5"])
        }
        defer { cleanup() }

        let start = Date()
        let task = Task {
            try await client.fetch(title: "RateLimited", artist: "Artist", album: "", duration: 180)
        }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 1.5)
        #expect(attempts.get() == 1)
    }

    @Test func rejectsOversizedDeclaredContentLengthBeforeReadingBody() async {
        let sentChunks = LockedCounter()
        let stopped = LockedCounter()
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient(maxResponseBytes: 128) { _ in
            .init(
                statusCode: 200,
                headers: ["Content-Length": "1024"],
                expectedContentLength: 1024,
                chunks: [Data(repeating: 0x61, count: 1024)],
                waitForStopBeforeFirstChunk: 0.5,
                onChunkSent: { sentChunks.set($0) },
                onStopped: { _ = stopped.increment() }
            )
        }
        defer { cleanup() }

        await #expect(throws: LRCLIBClientError.responseTooLarge(maxBytes: 128)) {
            _ = try await client.fetch(title: "Huge", artist: "Artist", album: "", duration: 180)
        }
        let deadline = Date().addingTimeInterval(0.5)
        while stopped.get() == 0 && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(stopped.get() == 1)
        #expect(sentChunks.get() == 0)
    }

    @Test func parsesRetryAfterSecondsAndHTTPDate() {
        #expect(LRCLIBClient.parseRetryAfter("3") == 3.0)
        #expect(LRCLIBClient.parseRetryAfter(" 0.25 ") == 0.25)
        #expect(LRCLIBClient.parseRetryAfter("-2") == 0)
        #expect(LRCLIBClient.parseRetryAfter("invalid") == nil)
        #expect(LRCLIBClient.parseRetryAfter(nil) == nil)

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let header = formatter.string(from: now.addingTimeInterval(4))
        let parsed = LRCLIBClient.parseRetryAfter(header, now: now)
        #expect(parsed != nil)
        #expect(abs((parsed ?? -1) - 4.0) <= 1.0)
    }

    @Test func rejectsOversizedStreamingResponseEarly() async {
        let sentChunks = LockedCounter()
        let chunks = (0..<50).map { _ in Data(repeating: 0x61, count: 100) }
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient(maxResponseBytes: 250) { _ in
            .init(
                statusCode: 200,
                expectedContentLength: -1,
                chunks: chunks,
                onChunkSent: { sentChunks.set($0) }
            )
        }
        defer { cleanup() }

        await #expect(throws: LRCLIBClientError.responseTooLarge(maxBytes: 250)) {
            _ = try await client.fetch(title: "StreamHuge", artist: "Artist", album: "", duration: 180)
        }
        // Should abort long before all 50 chunks (5000 bytes) are delivered.
        #expect(sentChunks.get() < 20)
    }

    @Test func throwsOnMalformedJSON() async {
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { _ in
            .init(statusCode: 200, body: Data("{not-valid-json".utf8))
        }
        defer { cleanup() }

        await #expect(throws: DecodingError.self) {
            _ = try await client.fetch(title: "Broken", artist: "Artist", album: "", duration: 180)
        }
    }

    @Test func rejectsCrossHostRedirectAndInsecureRedirect() async {
        let evilHost = "evil-\(UUID().uuidString.lowercased()).lrclib.invalid"
        let evilHits = LockedCounter()
        let unregisterEvil = MockLRCLIBURLProtocol.registerHost(evilHost) { _ in
            _ = evilHits.increment()
            return .init(statusCode: 200, body: Data("{}".utf8))
        }
        defer { unregisterEvil() }

        let (crossClient, crossCleanup) = MockLRCLIBURLProtocol.makeClient { _ in
            .init(
                statusCode: 302,
                redirectURL: URL(string: "https://\(evilHost)/api/get")!
            )
        }
        defer { crossCleanup() }

        await #expect(throws: LRCLIBClientError.unexpectedHost) {
            _ = try await crossClient.fetch(title: "Song", artist: "Artist", album: "", duration: 180)
        }
        #expect(evilHits.get() == 0)

        let (downgradeClient, downgradeCleanup) = MockLRCLIBURLProtocol.makeClient { request in
            .init(
                statusCode: 302,
                redirectURL: URL(string: "http://\(request.url!.host!)/api/get")!
            )
        }
        defer { downgradeCleanup() }

        await #expect(throws: LRCLIBClientError.insecureURL) {
            _ = try await downgradeClient.fetch(title: "Song", artist: "Artist", album: "", duration: 180)
        }
    }

    @Test func rejectsResponseHostMismatchWithoutRedirect() async {
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient { _ in
            .init(
                statusCode: 200,
                body: Data("{}".utf8),
                responseURL: URL(string: "https://spoofed.lrclib.invalid/api/get")!
            )
        }
        defer { cleanup() }

        await #expect(throws: LRCLIBClientError.unexpectedHost) {
            _ = try await client.fetch(title: "Song", artist: "Artist", album: "", duration: 180)
        }
    }

    @Test func defaultConfigDisablesURLCacheAndRequestsIgnoreStaleCache() async throws {
        let defaultConfig = LRCLIBClient.makeDefaultConfiguration()
        #expect(defaultConfig.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(defaultConfig.urlCache == nil)

        let host = "cache-\(UUID().uuidString.lowercased()).lrclib.invalid"
        let baseURL = URL(string: "https://\(host)")!
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.path = "/api/get"
        components.queryItems = [
            URLQueryItem(name: "track_name", value: "CachedSong"),
            URLQueryItem(name: "artist_name", value: "Artist"),
            URLQueryItem(name: "duration", value: "180"),
        ]
        let targetURL = components.url!

        let urlCache = URLCache(memoryCapacity: 1024 * 1024, diskCapacity: 0)
        let stalePayload = Data("""
        {
          "trackName": "Stale",
          "artistName": "Artist",
          "duration": 180,
          "syncedLyrics": "[00:01.00]Stale"
        }
        """.utf8)
        let staleResponse = HTTPURLResponse(
            url: targetURL,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Cache-Control": "max-age=3600", "Content-Type": "application/json"]
        )!
        urlCache.storeCachedResponse(
            CachedURLResponse(response: staleResponse, data: stalePayload),
            for: URLRequest(url: targetURL)
        )

        let networkHits = LockedCounter()
        let freshPayload = Data("""
        {
          "trackName": "Fresh",
          "artistName": "Artist",
          "duration": 180,
          "syncedLyrics": "[00:01.00]Fresh"
        }
        """.utf8)
        let (client, cleanup) = MockLRCLIBURLProtocol.makeClient(
            baseURL: baseURL,
            urlCache: urlCache,
            requestCachePolicy: .returnCacheDataElseLoad
        ) { _ in
            _ = networkHits.increment()
            return .init(statusCode: 200, body: freshPayload)
        }
        defer { cleanup() }

        let track = try await client.fetch(title: "CachedSong", artist: "Artist", album: "", duration: 180)
        #expect(networkHits.get() == 1)
        #expect(track?.trackName == "Fresh")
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
    #expect(ActivityTab.allCases == [.music, .fileTray, .clock, .tools])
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
