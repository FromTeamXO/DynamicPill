import Combine
import CryptoKit
import Foundation

struct LyricLine: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let time: TimeInterval
    let text: String
    let isInstrumental: Bool

    init(id: String, time: TimeInterval, text: String, isInstrumental: Bool = false) {
        self.id = id
        self.time = time
        self.text = text
        self.isInstrumental = isInstrumental
    }
}

struct LyricsTrack: Codable, Equatable, Sendable {
    let trackName: String
    let artistName: String
    let albumName: String
    let duration: TimeInterval
    let syncedLines: [LyricLine]
    let plainLyrics: String?
    let instrumental: Bool

    var isSynced: Bool { !syncedLines.isEmpty }

    var isEmpty: Bool {
        !instrumental
            && syncedLines.isEmpty
            && (plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
}

struct LyricsTrackKey: Hashable, Sendable {
    let title: String
    let artist: String
    let album: String
    let roundedDuration: Int

    init(title: String, artist: String, album: String, duration: TimeInterval) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.artist = artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.album = album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.roundedDuration = max(0, Int(duration.rounded()))
    }

    var cacheFileName: String {
        let raw = "\(artist)|\(title)|\(album)|\(roundedDuration)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".json"
    }
}

enum LRCParser {
    private static let timestampRegex = try! NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
    )
    private static let offsetRegex = try! NSRegularExpression(
        pattern: #"^\[offset:\s*([+-]?\d+)\s*\]$"#,
        options: [.caseInsensitive]
    )

    static let introInstrumentalThreshold: TimeInterval = 4.0
    static let gapInstrumentalThreshold: TimeInterval = 6.0

    static func parse(_ raw: String, trackDuration: TimeInterval = 0) -> [LyricLine] {
        var offsetSeconds: TimeInterval = 0
        var rawEntries: [(time: TimeInterval, text: String)] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let offsetMatch = offsetRegex.firstMatch(in: line, range: fullRange),
               let msRange = Range(offsetMatch.range(at: 1), in: line),
               let ms = Double(line[msRange]) {
                // Positive offset shifts lyrics earlier (subtract from timestamp).
                offsetSeconds = -ms / 1000.0
                continue
            }

            let matches = timestampRegex.matches(in: line, range: fullRange)
            guard !matches.isEmpty else { continue }

            let textStart = matches.last!.range.upperBound
            let text = textStart <= nsLine.length
                ? nsLine.substring(from: textStart).trimmingCharacters(in: .whitespacesAndNewlines)
                : ""

            for match in matches {
                guard let minRange = Range(match.range(at: 1), in: line),
                      let secRange = Range(match.range(at: 2), in: line),
                      let minutes = Double(line[minRange]),
                      let seconds = Double(line[secRange]) else {
                    continue
                }
                var fraction: Double = 0
                if match.range(at: 3).location != NSNotFound,
                   let fracRange = Range(match.range(at: 3), in: line) {
                    let fracStr = String(line[fracRange])
                    if let val = Double(fracStr) {
                        switch fracStr.count {
                        case 1: fraction = val / 10.0
                        case 2: fraction = val / 100.0
                        default: fraction = val / pow(10.0, Double(fracStr.count))
                        }
                    }
                }
                let time = max(0, minutes * 60.0 + seconds + fraction + offsetSeconds)
                rawEntries.append((time: time, text: text))
            }
        }

        guard !rawEntries.isEmpty else { return [] }

        rawEntries.sort { lhs, rhs in
            if lhs.time == rhs.time {
                // Prefer lyric text over empty marker at identical timestamps.
                return !lhs.text.isEmpty && rhs.text.isEmpty
            }
            return lhs.time < rhs.time
        }

        // Collapse into final lines with animated instrumental dots for intros and long interludes.
        var output: [LyricLine] = []
        var lineCounter = 0

        func appendLine(time: TimeInterval, text: String, instrumental: Bool) {
            if instrumental, output.last?.isInstrumental == true {
                return
            }
            let ms = Int((time * 1000.0).rounded())
            let id = "\(lineCounter)-\(ms)-\(instrumental ? "inst" : "txt")"
            lineCounter += 1
            output.append(LyricLine(id: id, time: time, text: text, isInstrumental: instrumental))
        }

        if let firstVocal = rawEntries.first(where: { !$0.text.isEmpty }),
           firstVocal.time >= introInstrumentalThreshold {
            let introTime: TimeInterval = 0
            appendLine(time: introTime, text: "", instrumental: true)
        }

        var lastVocalTime: TimeInterval?

        for entry in rawEntries {
            if entry.text.isEmpty {
                // Explicit blank LRC line denotes an instrumental break.
                if let prev = lastVocalTime, entry.time - prev >= 1.5 {
                    appendLine(time: entry.time, text: "", instrumental: true)
                } else if lastVocalTime == nil, entry.time < introInstrumentalThreshold {
                    appendLine(time: entry.time, text: "", instrumental: true)
                }
                continue
            }

            if let prev = lastVocalTime, entry.time - prev >= gapInstrumentalThreshold {
                // Insert dots shortly after the previous line if one wasn't already placed there.
                if output.last?.isInstrumental != true {
                    let dotTime = min(prev + 2.5, entry.time - 1.5)
                    appendLine(time: max(0, dotTime), text: "", instrumental: true)
                }
            }

            appendLine(time: entry.time, text: entry.text, instrumental: false)
            lastVocalTime = entry.time
        }

        if let last = lastVocalTime, trackDuration > 0, trackDuration - last >= gapInstrumentalThreshold + 4 {
            appendLine(time: last + 3.0, text: "", instrumental: true)
        }

        return output
    }

    static func activeLineIndex(in lines: [LyricLine], at elapsed: TimeInterval, lead: TimeInterval = 0.08) -> Int? {
        guard !lines.isEmpty else { return nil }
        let target = max(0, elapsed) + lead
        var low = 0
        var high = lines.count - 1
        var result: Int?

        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= target {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}

final class LyricsCache: @unchecked Sendable {
    private struct Entry: Codable {
        let track: LyricsTrack?
        let cachedAt: Date
    }

    private let directory: URL
    private let positiveTTL: TimeInterval
    private let negativeTTL: TimeInterval
    private let lock = NSLock()
    private var memory: [LyricsTrackKey: Entry] = [:]
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(
        directory: URL? = nil,
        positiveTTL: TimeInterval = 60 * 60 * 24 * 30,
        negativeTTL: TimeInterval = 300
    ) {
        if let directory {
            self.directory = directory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            self.directory = caches.appendingPathComponent("DynamicPill/Lyrics", isDirectory: true)
        }
        self.positiveTTL = positiveTTL
        self.negativeTTL = negativeTTL
    }

    enum LookupResult: Sendable {
        case hit(LyricsTrack?)
        case miss
    }

    func lookup(for key: LyricsTrackKey, now: Date = Date()) -> LookupResult {
        lock.lock()
        if let cached = memory[key] {
            lock.unlock()
            if isFresh(cached, now: now) {
                return .hit(cached.track)
            }
            remove(for: key)
            return .miss
        }
        lock.unlock()

        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url),
              let entry = try? decoder.decode(Entry.self, from: data) else {
            return .miss
        }
        guard isFresh(entry, now: now) else {
            try? FileManager.default.removeItem(at: url)
            return .miss
        }

        lock.lock()
        memory[key] = entry
        lock.unlock()
        return .hit(entry.track)
    }

    func store(_ track: LyricsTrack?, for key: LyricsTrackKey, now: Date = Date()) {
        let entry = Entry(track: track, cachedAt: now)
        lock.lock()
        memory[key] = entry
        lock.unlock()

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try encoder.encode(entry)
            try data.write(to: fileURL(for: key), options: .atomic)
        } catch {
            // Disk cache failure should never interrupt lyric playback.
        }
    }

    func remove(for key: LyricsTrackKey) {
        lock.lock()
        memory.removeValue(forKey: key)
        lock.unlock()
        try? FileManager.default.removeItem(at: fileURL(for: key))
    }

    private func isFresh(_ entry: Entry, now: Date) -> Bool {
        let ttl = entry.track == nil ? negativeTTL : positiveTTL
        return now.timeIntervalSince(entry.cachedAt) < ttl
    }

    private func fileURL(for key: LyricsTrackKey) -> URL {
        directory.appendingPathComponent(key.cacheFileName, isDirectory: false)
    }
}

struct LRCLIBResponse: Decodable, Sendable {
    let trackName: String?
    let artistName: String?
    let albumName: String?
    let duration: Double?
    let instrumental: Bool?
    let plainLyrics: String?
    let syncedLyrics: String?

    func toTrack(fallbackTitle: String, fallbackArtist: String, fallbackAlbum: String, fallbackDuration: TimeInterval) -> LyricsTrack {
        let resolvedDuration = duration ?? fallbackDuration
        let synced = syncedLyrics.map { LRCParser.parse($0, trackDuration: resolvedDuration) } ?? []
        let plain = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
        return LyricsTrack(
            trackName: trackName?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? fallbackTitle,
            artistName: artistName?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? fallbackArtist,
            albumName: albumName?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? fallbackAlbum,
            duration: resolvedDuration,
            syncedLines: synced,
            plainLyrics: plain?.nonEmpty,
            instrumental: instrumental ?? false
        )
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

struct LRCLIBClient: Sendable {
    static let userAgent = "DynamicPill/3.11.0 (+https://github.com/FromTeamXO/DynamicPill)"
    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 15
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.urlCache = nil
            self.session = URLSession(configuration: config)
        }
    }

    func fetch(title: String, artist: String, album: String, duration: TimeInterval) async throws -> LyricsTrack? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return nil }

        var exact: LyricsTrack?
        var exactFailure: Error?
        if !trimmedArtist.isEmpty {
            do {
                exact = try await fetchExact(title: trimmedTitle, artist: trimmedArtist, album: trimmedAlbum, duration: duration)
                if exact?.isSynced == true || exact?.instrumental == true { return exact }
            } catch {
                try Task.checkCancellation()
                exactFailure = error
            }
        }

        do {
            if let result = try await fetchSearch(title: trimmedTitle, artist: trimmedArtist, album: trimmedAlbum, duration: duration) {
                return result.isSynced ? result : (exact ?? result)
            }
            let simpler = Self.searchTerms(title: trimmedTitle, artist: trimmedArtist)
            if simpler != (trimmedTitle, trimmedArtist),
               let result = try await fetchSearch(title: simpler.0, artist: simpler.1, album: trimmedAlbum, duration: duration) {
                return result.isSynced ? result : (exact ?? result)
            }
        } catch {
            try Task.checkCancellation()
            if let exact { return exact }
            throw error
        }
        if let exactFailure { throw exactFailure }
        return exact
    }

    static func searchTerms(title: String, artist: String) -> (String, String) {
        let clean = title.replacingOccurrences(
            of: #"(?i)\s*[\[(](?:feat\.?|ft\.?|featuring)\s+[^\])]+[\])]"#,
            with: "", options: .regularExpression
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = artist.components(separatedBy: " & ").first ?? artist
        return (clean.isEmpty ? title : clean, primary.isEmpty ? artist : primary)
    }

    private func fetchExact(title: String, artist: String, album: String, duration: TimeInterval) async throws -> LyricsTrack? {
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded()))))
        }
        try Task.checkCancellation()
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        request.timeoutInterval = 6
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(LRCLIBResponse.self, from: data)
        let track = decoded.toTrack(fallbackTitle: title, fallbackArtist: artist, fallbackAlbum: album, fallbackDuration: duration)
        return track.isEmpty ? nil : track
    }

    private func fetchSearch(title: String, artist: String, album: String, duration: TimeInterval) async throws -> LyricsTrack? {
        var components = URLComponents(string: "https://lrclib.net/api/search")!
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        try Task.checkCancellation()
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let results = try JSONDecoder().decode([LRCLIBResponse].self, from: data)
        guard !results.isEmpty else { return nil }

        // Score candidates: strongly prefer synced lyrics and close duration match.
        let best = results
            .filter { !(($0.instrumental ?? false) == false && ($0.syncedLyrics ?? "").isEmpty && ($0.plainLyrics ?? "").isEmpty) }
            .max { lhs, rhs in
                score(lhs, targetDuration: duration) < score(rhs, targetDuration: duration)
            }

        guard let best else { return nil }
        let track = best.toTrack(fallbackTitle: title, fallbackArtist: artist, fallbackAlbum: album, fallbackDuration: duration)
        return track.isEmpty ? nil : track
    }

    private func score(_ candidate: LRCLIBResponse, targetDuration: TimeInterval) -> Double {
        var total = 0.0
        if let synced = candidate.syncedLyrics, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            total += 100
        } else if candidate.instrumental == true {
            total += 60
        } else if let plain = candidate.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            total += 25
        }
        if targetDuration > 0, let candidateDuration = candidate.duration {
            let diff = abs(candidateDuration - targetDuration)
            if diff <= 2 {
                total += 40
            } else if diff <= 5 {
                total += 28
            } else if diff <= 12 {
                total += 12
            } else {
                total -= min(diff, 60)
            }
        }
        return total
    }
}

@MainActor
final class LyricsDrawerMotion: ObservableObject {
    @Published fileprivate(set) var progress = 0.0
}

@MainActor
final class LyricsController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded(LyricsTrack)
        case notFound
        case error(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var activeIndex: Int?
    @Published private(set) var currentTrackKey: LyricsTrackKey?
    // Run one reversible timeline. Keep the lyrics mounted until the last frame.
    let drawer = LyricsDrawerMotion()
    var drawerProgress: Double { drawer.progress }
    private var drawerTime: Double = 0
    var requestDrawerFrames: (() -> Void)?
    var drawerMoving: Bool { drawerTime != (isPanelOpen ? 1 : 0) }

    func advanceDrawer(seconds: Double, finish: Bool = false) {
        guard drawerMoving else { return }
        let step = finish ? 1 : seconds / 0.42
        drawerTime = min(1, max(0, drawerTime + (isPanelOpen ? step : -step)))
        // Quintic easing starts and stops with zero velocity and acceleration.
        let t = drawerTime
        drawer.progress = t * t * t * (10 + t * (6 * t - 15))
    }

    @Published var isPanelOpen = false {
        didSet {
            guard oldValue != isPanelOpen else { return }
            requestDrawerFrames?()
            if isPanelOpen {
                switch phase {
                case .error, .notFound: retry()
                default: refreshForCurrentState(force: false)
                }
            }
        }
    }
    @Published var isPinned = false

    private let media: MediaRemoteController
    private let cache: LyricsCache
    private let client: LRCLIBClient
    private var cancellables = Set<AnyCancellable>()
    private var fetchTask: Task<Void, Never>?
    private var lastObservedTime: TimeInterval = 0
    private var lastObservedDate: Date = Date()

    var currentTrack: LyricsTrack? {
        if case let .loaded(track) = phase { return track }
        return nil
    }

    init(
        media: MediaRemoteController,
        cache: LyricsCache = LyricsCache(),
        client: LRCLIBClient = LRCLIBClient()
    ) {
        self.media = media
        self.cache = cache
        self.client = client

        media.$state
            .sink { [weak self] state in
                self?.observeMediaState(state)
            }
            .store(in: &cancellables)

        media.$trackChangeToken
            .dropFirst()
            .sink { [weak self] _ in
                guard let self else { return }
                self.refreshForCurrentState(force: false)
            }
            .store(in: &cancellables)
    }

    /// Returns a smooth interpolated playback position between media updates.
    func interpolatedElapsed(at now: Date = Date()) -> TimeInterval {
        let state = media.state
        guard state.hasMedia else { return 0 }
        guard state.isPlaying else { return state.elapsedTime }
        let rate = state.playbackRate > 0 ? state.playbackRate : 1.0
        let delta = max(0, now.timeIntervalSince(lastObservedDate))
        let raw = lastObservedTime + delta * rate
        return state.duration > 0 ? min(raw, state.duration) : raw
    }

    func updateActiveLine(at elapsed: TimeInterval) {
        guard case let .loaded(track) = phase, track.isSynced else {
            if activeIndex != nil { activeIndex = nil }
            return
        }
        let next = LRCParser.activeLineIndex(in: track.syncedLines, at: elapsed)
        if activeIndex != next {
            activeIndex = next
        }
    }

    func seek(to line: LyricLine) {
        guard media.canControl else { return }
        lastObservedTime = line.time
        lastObservedDate = Date()
        media.seek(to: line.time)
        updateActiveLine(at: line.time)
    }

    func retry() {
        if let key = currentTrackKey {
            cache.remove(for: key)
        }
        refreshForCurrentState(for: media.state, force: true)
    }

    private func observeMediaState(_ state: NowPlayingState) {
        lastObservedTime = state.elapsedTime
        lastObservedDate = Date()

        guard state.hasMedia else {
            if currentTrackKey != nil || phase != .idle {
                fetchTask?.cancel()
                fetchTask = nil
                currentTrackKey = nil
                phase = .idle
                activeIndex = nil
            }
            return
        }

        let key = LyricsTrackKey(title: state.title, artist: state.artist, album: state.album, duration: state.duration)
        if key != currentTrackKey {
            refreshForCurrentState(for: state, force: false)
        } else {
            updateActiveLine(at: state.elapsedTime)
        }
    }

    func refreshForCurrentState(for suppliedState: NowPlayingState? = nil, force: Bool) {
        let state = suppliedState ?? media.state
        guard state.hasMedia else {
            fetchTask?.cancel()
            fetchTask = nil
            currentTrackKey = nil
            phase = .idle
            activeIndex = nil
            return
        }

        let key = LyricsTrackKey(title: state.title, artist: state.artist, album: state.album, duration: state.duration)
        if !force && key == currentTrackKey {
            if phase != .idle {
                updateActiveLine(at: state.elapsedTime)
                return
            }
        }

        currentTrackKey = key
        fetchTask?.cancel()
        fetchTask = nil

        // Always consult local cache immediately for instant feedback.
        if !force, case let .hit(cachedTrack) = cache.lookup(for: key) {
            if let cachedTrack {
                phase = .loaded(cachedTrack)
                updateActiveLine(at: state.elapsedTime)
            } else {
                phase = .notFound
                activeIndex = nil
            }
            return
        }

        // Only hit the network when the lyrics panel is actually open.
        guard isPanelOpen else {
            phase = .idle
            activeIndex = nil
            return
        }

        phase = .loading
        activeIndex = nil

        let title = state.title
        let artist = state.artist
        let album = state.album
        let duration = state.duration
        let cache = self.cache
        let client = self.client

        fetchTask = Task { [weak self] in
            do {
                let track = try await client.fetch(title: title, artist: artist, album: album, duration: duration)
                guard !Task.isCancelled else { return }
                cache.store(track, for: key)
                await MainActor.run {
                    guard let self, self.currentTrackKey == key else { return }
                    if let track {
                        self.phase = .loaded(track)
                        self.updateActiveLine(at: self.interpolatedElapsed())
                    } else {
                        self.phase = .notFound
                        self.activeIndex = nil
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.currentTrackKey == key else { return }
                    self.phase = .error("Could not load lyrics")
                    self.activeIndex = nil
                }
            }
        }
    }
}
