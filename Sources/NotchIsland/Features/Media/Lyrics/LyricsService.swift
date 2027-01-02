import Combine
import CryptoKit
import Foundation
import os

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
        self.roundedDuration = Self.sanitizedDurationSeconds(duration)
    }

    static func sanitizedDurationSeconds(_ duration: TimeInterval) -> Int {
        guard duration.isFinite, duration >= 0 else { return 0 }
        let rounded = duration.rounded()
        guard rounded < Double(Int.max) else { return Int.max }
        return max(0, Int(rounded))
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
                let time = max(0, minutes * 60.0 + seconds + fraction)
                rawEntries.append((time: time, text: text))
            }
        }

        guard !rawEntries.isEmpty else { return [] }

        // LRC offset is global, including when it follows the last timestamp.
        if offsetSeconds.isFinite && abs(offsetSeconds) < 1e9 && offsetSeconds != 0 {
            rawEntries = rawEntries.map { (max(0, $0.time + offsetSeconds), $0.text) }
        }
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
    static let defaultMaxEntries = 500
    static let defaultMaxBytes = 16 * 1024 * 1024

    private struct Entry: Codable {
        let track: LyricsTrack?
        let cachedAt: Date
    }

    private let directory: URL
    private let positiveTTL: TimeInterval
    private let negativeTTL: TimeInterval
    private let maxEntries: Int
    private let maxBytes: Int
    private let pruneInterval: TimeInterval
    private let pruneStoreThreshold: Int
    private let queue = DispatchQueue(label: "DynamicPill.LyricsCache", qos: .utility)
    private var memory: [LyricsTrackKey: Entry] = [:]
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var storesSinceLastPrune = 0
    private var lastPruneDate: Date?
    private var knownDiskBytes = 0

    init(
        directory: URL? = nil,
        positiveTTL: TimeInterval = 60 * 60 * 24 * 30,
        negativeTTL: TimeInterval = 300,
        maxEntries: Int = LyricsCache.defaultMaxEntries,
        maxBytes: Int = LyricsCache.defaultMaxBytes,
        pruneInterval: TimeInterval = 60 * 5,
        pruneStoreThreshold: Int = 25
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
        self.maxEntries = max(0, maxEntries)
        self.maxBytes = max(0, maxBytes)
        self.pruneInterval = max(0, pruneInterval)
        self.pruneStoreThreshold = max(1, pruneStoreThreshold)
    }

    enum LookupResult: Sendable {
        case hit(LyricsTrack?)
        case miss
    }

    func lookup(for key: LyricsTrackKey, now: Date = Date()) -> LookupResult {
        queue.sync {
            if let cached = memory[key] {
                if isFresh(cached, now: now) {
                    return .hit(cached.track)
                }
                removeLocked(for: key)
                return .miss
            }

            let url = fileURL(for: key)
            guard let data = try? Data(contentsOf: url),
                  let entry = try? decoder.decode(Entry.self, from: data) else {
                return .miss
            }
            guard isFresh(entry, now: now) else {
                knownDiskBytes = max(0, knownDiskBytes - data.count)
                try? FileManager.default.removeItem(at: url)
                return .miss
            }

            if maxEntries == 0 {
                memory.removeAll()
            } else {
                memory[key] = entry
                evictMemoryIfNeededLocked(now: now)
            }
            return .hit(entry.track)
        }
    }

    var currentKnownDiskBytes: Int {
        queue.sync { knownDiskBytes }
    }

    var currentMemoryCount: Int {
        queue.sync { memory.count }
    }

    func store(_ track: LyricsTrack?, for key: LyricsTrackKey, now: Date = Date()) {
        queue.sync {
            let entry = Entry(track: track, cachedAt: now)
            memory[key] = entry

            do {
                let fm = FileManager.default
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                let data = try encoder.encode(entry)
                let url = fileURL(for: key)
                let previousSize = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { max(0, $0) } ?? 0
                try data.write(to: url, options: .atomic)
                try? fm.setAttributes([.modificationDate: now], ofItemAtPath: url.path)

                storesSinceLastPrune += 1
                knownDiskBytes = max(0, knownDiskBytes - previousSize) + data.count
                if shouldPruneLocked(now: now) {
                    pruneLocked(now: now)
                }
            } catch {
                // Disk cache failure should never interrupt lyric playback.
                evictMemoryIfNeededLocked(now: now)
            }
        }
    }

    func remove(for key: LyricsTrackKey) {
        queue.sync {
            removeLocked(for: key)
        }
    }

    func prune(now: Date = Date()) {
        queue.sync {
            pruneLocked(now: now)
        }
    }

    private func evictMemoryIfNeededLocked(now: Date) {
        guard memory.count > maxEntries else { return }
        if maxEntries == 0 {
            memory.removeAll()
            return
        }
        memory = memory.filter { isFresh($0.value, now: now) }
        guard memory.count > maxEntries else { return }
        let overflow = memory.count - maxEntries
        let oldestKeys = memory
            .sorted { lhs, rhs in
                if lhs.value.cachedAt != rhs.value.cachedAt {
                    return lhs.value.cachedAt < rhs.value.cachedAt
                }
                return lhs.key.cacheFileName < rhs.key.cacheFileName
            }
            .prefix(overflow)
            .map(\.key)
        for oldKey in oldestKeys {
            memory.removeValue(forKey: oldKey)
        }
    }

    private func removeLocked(for key: LyricsTrackKey) {
        memory.removeValue(forKey: key)
        let url = fileURL(for: key)
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 0 {
            knownDiskBytes = max(0, knownDiskBytes - size)
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func shouldPruneLocked(now: Date) -> Bool {
        if memory.count > maxEntries || knownDiskBytes > maxBytes {
            return true
        }
        if storesSinceLastPrune >= pruneStoreThreshold {
            return true
        }
        guard let lastPruneDate else {
            return true
        }
        return now.timeIntervalSince(lastPruneDate) >= pruneInterval
    }

    private func pruneLocked(now: Date) {
        storesSinceLastPrune = 0
        lastPruneDate = now

        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            knownDiskBytes = 0
            return
        }

        struct DiskItem {
            let url: URL
            let fileName: String
            let size: Int
            let modifiedAt: Date
            let cachedAt: Date
        }

        var survivors: [DiskItem] = []
        var removedFileNames = Set<String>()
        var totalBytes = 0

        for url in urls where url.pathExtension.lowercased() == "json" {
            let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey]
            )
            guard values?.isRegularFile == true, values?.isSymbolicLink != true else { continue }

            let fileName = url.lastPathComponent
            let size = max(0, values?.fileSize ?? 0)
            let modifiedAt = values?.contentModificationDate ?? .distantPast

            guard let data = try? Data(contentsOf: url),
                  let entry = try? decoder.decode(Entry.self, from: data),
                  isFresh(entry, now: now) else {
                try? fm.removeItem(at: url)
                removedFileNames.insert(fileName)
                continue
            }

            let effectiveSize = max(size, data.count)
            totalBytes += effectiveSize
            survivors.append(DiskItem(
                url: url,
                fileName: fileName,
                size: effectiveSize,
                modifiedAt: modifiedAt,
                cachedAt: entry.cachedAt
            ))
        }

        if survivors.count > maxEntries || totalBytes > maxBytes {
            survivors.sort { lhs, rhs in
                if lhs.modifiedAt != rhs.modifiedAt {
                    return lhs.modifiedAt < rhs.modifiedAt
                }
                if lhs.cachedAt != rhs.cachedAt {
                    return lhs.cachedAt < rhs.cachedAt
                }
                return lhs.fileName < rhs.fileName
            }

            var remainingCount = survivors.count
            for item in survivors {
                if remainingCount <= maxEntries && totalBytes <= maxBytes {
                    break
                }
                try? fm.removeItem(at: item.url)
                removedFileNames.insert(item.fileName)
                remainingCount -= 1
                totalBytes = max(0, totalBytes - item.size)
            }
        }

        knownDiskBytes = totalBytes
        memory = memory.filter { key, entry in
            !removedFileNames.contains(key.cacheFileName) && isFresh(entry, now: now)
        }
        evictMemoryIfNeededLocked(now: now)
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

enum LRCLIBClientError: Error, Equatable, Sendable {
    case insecureURL
    case unexpectedHost
    case responseTooLarge(maxBytes: Int)
    case httpStatus(Int)
    case invalidResponse
}

struct LRCLIBClient: Sendable {
    static let userAgent = "DynamicPill/3.15.0 (+https://github.com/FromTeamXO/DynamicPill)"
    static let defaultMaxResponseBytes = 2 * 1024 * 1024
    static let defaultMaxRetries = 2
    static let defaultBaseRetryDelay: TimeInterval = 0.2
    static let defaultMaxRetryAfter: TimeInterval = 5.0

    private static let httpDateFormatters = OSAllocatedUnfairLock<[DateFormatter]>(
        uncheckedState: [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM d HH:mm:ss yyyy",
        ].map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = format
            return formatter
        }
    )

    private let session: URLSession
    private let baseURL: URL
    private let allowedHost: String?
    private let maxResponseBytes: Int
    private let maxRetries: Int
    private let baseRetryDelay: TimeInterval
    private let maxRetryAfter: TimeInterval

    static func makeDefaultConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return config
    }

    init(
        session: URLSession? = nil,
        baseURL: URL = URL(string: "https://lrclib.net")!,
        maxResponseBytes: Int = LRCLIBClient.defaultMaxResponseBytes,
        maxRetries: Int = LRCLIBClient.defaultMaxRetries,
        baseRetryDelay: TimeInterval = LRCLIBClient.defaultBaseRetryDelay,
        maxRetryAfter: TimeInterval = LRCLIBClient.defaultMaxRetryAfter
    ) {
        if let session {
            self.session = session
        } else {
            self.session = URLSession(configuration: Self.makeDefaultConfiguration())
        }
        self.baseURL = baseURL
        self.allowedHost = baseURL.host?.lowercased()
        self.maxResponseBytes = max(0, maxResponseBytes)
        self.maxRetries = max(0, maxRetries)
        self.baseRetryDelay = max(0, baseRetryDelay)
        self.maxRetryAfter = max(0, maxRetryAfter)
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
                switch error {
                case LRCLIBClientError.httpStatus(503), URLError.timedOut, is DecodingError:
                    exactFailure = error
                default: throw error
                }
            }
        }

        do {
            if let result = try await fetchSearch(title: trimmedTitle, artist: trimmedArtist, album: trimmedAlbum, duration: duration) {
                return result.isSynced ? result : (exact ?? result)
            }
            let simpler = Self.searchTerms(title: trimmedTitle, artist: trimmedArtist)
            let cleanedAlbum = Self.cleanedAlbumName(trimmedAlbum)
            if simpler != (trimmedTitle, trimmedArtist),
               let result = try await fetchSearch(title: simpler.0, artist: simpler.1, album: cleanedAlbum, duration: duration) {
                return result.isSynced ? result : (exact ?? result)
            }
            let candidates = Self.artistCandidates(from: trimmedArtist)
            var secondaryAttempts = 0
            for candidate in candidates {
                guard candidate.caseInsensitiveCompare(trimmedArtist) != .orderedSame,
                      candidate.caseInsensitiveCompare(simpler.1) != .orderedSame else { continue }
                secondaryAttempts += 1
                if let result = try await fetchSearch(
                    title: simpler.0,
                    artist: candidate,
                    album: cleanedAlbum,
                    duration: duration,
                    strictDurationMatch: true
                ) {
                    return result.isSynced ? result : (exact ?? result)
                }
                if secondaryAttempts >= 2 { break }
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
        let primary = artistCandidates(from: artist).first ?? artist.trimmingCharacters(in: .whitespacesAndNewlines)
        return (clean.isEmpty ? title : clean, primary.isEmpty ? artist : primary)
    }

    static func artistCandidates(from artist: String) -> [String] {
        let pattern = #"(?i)(?:,\s*|\s+&\s+|;\s*|;|\s+x\s+|\s+feat\.?\s+|\s+ft\.?\s+)"#
        let parts: [String]
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(artist.startIndex..<artist.endIndex, in: artist)
            var tokens: [String] = []
            var cursor = artist.startIndex
            for match in regex.matches(in: artist, range: range) {
                guard let matchRange = Range(match.range, in: artist) else { continue }
                let segment = String(artist[cursor..<matchRange.lowerBound])
                tokens.append(segment)
                cursor = matchRange.upperBound
            }
            tokens.append(String(artist[cursor..<artist.endIndex]))
            parts = tokens
        } else {
            parts = [artist]
        }

        var seen = Set<String>()
        var result: [String] = []
        for raw in parts {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(trimmed)
            if result.count >= 4 { break }
        }
        return result
    }

    private static func cleanedAlbumName(_ album: String) -> String {
        let cleaned = album.replacingOccurrences(
            of: #"(?i)\s*[\[(](?:original motion picture soundtrack|soundtrack|deluxe(?: edition)?|expanded edition|remastered(?:\s+\d{4})?)[^\])]*[\])]"#,
            with: "",
            options: .regularExpression
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? album : cleaned
    }

    private func fetchExact(title: String, artist: String, album: String, duration: TimeInterval) async throws -> LyricsTrack? {
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
        ]
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if duration.isFinite && duration > 0 {
            let rounded = LyricsTrackKey.sanitizedDurationSeconds(duration)
            if rounded > 0 {
                items.append(URLQueryItem(name: "duration", value: String(rounded)))
            }
        }
        guard let url = makeURL(path: "/api/get", queryItems: items) else { return nil }
        guard let data = try await fetchData(from: url) else { return nil }

        let decoded = try JSONDecoder().decode(LRCLIBResponse.self, from: data)
        let track = decoded.toTrack(fallbackTitle: title, fallbackArtist: artist, fallbackAlbum: album, fallbackDuration: duration)
        return track.isEmpty ? nil : track
    }

    private func fetchSearch(
        title: String,
        artist: String,
        album: String,
        duration: TimeInterval,
        strictDurationMatch: Bool = false
    ) async throws -> LyricsTrack? {
        var items = [URLQueryItem(name: "track_name", value: title)]
        if !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        guard let url = makeURL(path: "/api/search", queryItems: items) else { return nil }
        guard let data = try await fetchData(from: url) else { return nil }

        let results = try JSONDecoder().decode([LRCLIBResponse].self, from: data)
        guard !results.isEmpty else { return nil }

        let targetTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Score candidates: strongly prefer synced lyrics and close duration match.
        let filtered = results.filter { candidate in
            let hasContent = (candidate.instrumental ?? false)
                || !(candidate.syncedLyrics ?? "").isEmpty
                || !(candidate.plainLyrics ?? "").isEmpty
            guard hasContent else { return false }
            if strictDurationMatch {
                if let candidateTitle = candidate.trackName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   !candidateTitle.isEmpty,
                   candidateTitle != targetTitle {
                    return false
                }
                if duration.isFinite && duration > 0 {
                    guard let candidateDuration = candidate.duration,
                          abs(candidateDuration - duration) <= 12 else {
                        return false
                    }
                }
            }
            return true
        }

        let best = filtered.max { lhs, rhs in
            score(lhs, targetDuration: duration) < score(rhs, targetDuration: duration)
        }

        guard let best else { return nil }
        let track = best.toTrack(fallbackTitle: title, fallbackArtist: artist, fallbackAlbum: album, fallbackDuration: duration)
        return track.isEmpty ? nil : track
    }

    private func makeURL(path: String, queryItems: [URLQueryItem]) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.path = path
        components.queryItems = queryItems
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    private enum FetchResult: Sendable {
        case data(Data)
        case notFound
        case retryable(statusCode: Int, retryAfter: String?)
    }

    private final class DelegateHolder: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var delegate: RequestDelegate?

        func set(_ delegate: RequestDelegate) {
            let shouldCancel: Bool
            lock.lock()
            shouldCancel = cancelled
            if !cancelled {
                self.delegate = delegate
            }
            lock.unlock()
            if shouldCancel {
                delegate.cancel()
            }
        }

        func clear() {
            lock.lock()
            delegate = nil
            lock.unlock()
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let current = delegate
            lock.unlock()
            current?.cancel()
        }
    }

    private final class RequestDelegate: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
        private let allowedHost: String?
        private let maxResponseBytes: Int
        private let lock = NSLock()
        private var continuation: CheckedContinuation<FetchResult, Error>?
        private var task: URLSessionDataTask?
        private var cancelled = false
        private var resumed = false
        private var buffer = Data()

        init(
            allowedHost: String?,
            maxResponseBytes: Int,
            continuation: CheckedContinuation<FetchResult, Error>
        ) {
            self.allowedHost = allowedHost
            self.maxResponseBytes = maxResponseBytes
            self.continuation = continuation
        }

        func start(task: URLSessionDataTask) {
            task.delegate = self
            let shouldCancel: Bool
            let contToCancel: CheckedContinuation<FetchResult, Error>?
            lock.lock()
            if cancelled {
                shouldCancel = true
                contToCancel = takeContinuationLocked()
            } else {
                shouldCancel = false
                contToCancel = nil
                self.task = task
            }
            lock.unlock()

            if shouldCancel {
                task.cancel()
                contToCancel?.resume(throwing: CancellationError())
            } else {
                task.resume()
            }
        }

        func cancel() {
            let taskToCancel: URLSessionDataTask?
            let contToResume: CheckedContinuation<FetchResult, Error>?
            lock.lock()
            cancelled = true
            taskToCancel = task
            task = nil
            buffer.removeAll(keepingCapacity: false)
            contToResume = takeContinuationLocked()
            lock.unlock()

            taskToCancel?.cancel()
            contToResume?.resume(throwing: CancellationError())
        }

        private func finish(_ result: Result<FetchResult, Error>) -> URLSessionDataTask? {
            lock.lock()
            let cont = takeContinuationLocked()
            let taskToCancel: URLSessionDataTask?
            if cont != nil {
                taskToCancel = task
                task = nil
                buffer.removeAll(keepingCapacity: false)
            } else {
                taskToCancel = nil
            }
            lock.unlock()
            cont?.resume(with: result)
            return taskToCancel
        }

        private func takeContinuationLocked() -> CheckedContinuation<FetchResult, Error>? {
            guard !resumed else { return nil }
            resumed = true
            let cont = continuation
            continuation = nil
            return cont
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            guard let targetURL = request.url,
                  targetURL.scheme?.lowercased() == "https" else {
                completionHandler(nil)
                task.cancel()
                _ = finish(.failure(LRCLIBClientError.insecureURL))
                return
            }
            guard let allowedHost,
                  targetURL.host?.lowercased() == allowedHost else {
                completionHandler(nil)
                task.cancel()
                _ = finish(.failure(LRCLIBClientError.unexpectedHost))
                return
            }
            var sanitized = request
            sanitized.cachePolicy = .reloadIgnoringLocalCacheData
            if sanitized.value(forHTTPHeaderField: "User-Agent") == nil {
                sanitized.setValue(LRCLIBClient.userAgent, forHTTPHeaderField: "User-Agent")
            }
            completionHandler(sanitized)
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            guard let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.failure(LRCLIBClientError.invalidResponse))
                return
            }
            guard http.url?.scheme?.lowercased() == "https" else {
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.failure(LRCLIBClientError.insecureURL))
                return
            }
            guard let allowedHost,
                  http.url?.host?.lowercased() == allowedHost else {
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.failure(LRCLIBClientError.unexpectedHost))
                return
            }

            if http.statusCode == 404 {
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.success(.notFound))
                return
            }

            if http.statusCode == 429 || (500...599).contains(http.statusCode) {
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After")
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.success(.retryable(statusCode: http.statusCode, retryAfter: retryAfter)))
                return
            }

            guard (200...299).contains(http.statusCode) else {
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.failure(LRCLIBClientError.httpStatus(http.statusCode)))
                return
            }

            if let declaredLength = LRCLIBClient.declaredContentLength(from: http),
               declaredLength > Int64(maxResponseBytes) {
                completionHandler(.cancel)
                dataTask.cancel()
                _ = finish(.failure(LRCLIBClientError.responseTooLarge(maxBytes: maxResponseBytes)))
                return
            }

            lock.lock()
            if !resumed && !cancelled {
                buffer.removeAll(keepingCapacity: false)
                if http.expectedContentLength > 0, http.expectedContentLength <= Int64(maxResponseBytes) {
                    buffer.reserveCapacity(Int(http.expectedContentLength))
                }
                lock.unlock()
                completionHandler(.allow)
            } else {
                lock.unlock()
                completionHandler(.cancel)
            }
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            var exceeded = false
            lock.lock()
            if resumed || cancelled {
                lock.unlock()
                return
            }
            if data.count > maxResponseBytes - buffer.count {
                exceeded = true
            } else {
                buffer.append(data)
            }
            lock.unlock()

            if exceeded {
                dataTask.cancel()
                _ = finish(.failure(LRCLIBClientError.responseTooLarge(maxBytes: maxResponseBytes)))
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                _ = finish(.failure(error))
                return
            }
            lock.lock()
            if resumed || cancelled {
                lock.unlock()
                return
            }
            let resultData = buffer
            let cont = takeContinuationLocked()
            self.task = nil
            buffer.removeAll(keepingCapacity: false)
            lock.unlock()
            cont?.resume(returning: .data(resultData))
        }
    }

    private func performRequest(_ request: URLRequest) async throws -> FetchResult {
        let holder = DelegateHolder()
        defer { holder.clear() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let delegate = RequestDelegate(
                    allowedHost: allowedHost,
                    maxResponseBytes: maxResponseBytes,
                    continuation: continuation
                )
                holder.set(delegate)
                let task = session.dataTask(with: request)
                delegate.start(task: task)
            }
        } onCancel: {
            holder.cancel()
        }
    }

    private func fetchData(from url: URL) async throws -> Data? {
        guard url.scheme?.lowercased() == "https" else {
            throw LRCLIBClientError.insecureURL
        }
        guard let allowedHost, url.host?.lowercased() == allowedHost else {
            throw LRCLIBClientError.unexpectedHost
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        for attempt in 0...maxRetries {
            try Task.checkCancellation()

            switch try await performRequest(request) {
            case .data(let data):
                return data
            case .notFound:
                return nil
            case .retryable(let statusCode, let retryAfterHeader):
                if attempt < maxRetries {
                    let retryAfter = Self.parseRetryAfter(retryAfterHeader)
                    let backoff = baseRetryDelay * pow(2.0, Double(attempt))
                    let delay = min(max(0, retryAfter ?? backoff), maxRetryAfter)
                    if delay > 0 {
                        try await Task.sleep(for: .seconds(delay))
                    } else {
                        try Task.checkCancellation()
                    }
                    continue
                }
                throw LRCLIBClientError.httpStatus(statusCode)
            }
        }

        throw LRCLIBClientError.invalidResponse
    }

    private static func declaredContentLength(from response: HTTPURLResponse) -> Int64? {
        var lengths: [Int64] = []
        if response.expectedContentLength >= 0 {
            lengths.append(response.expectedContentLength)
        }
        if let raw = response.value(forHTTPHeaderField: "Content-Length")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = Int64(raw),
           parsed >= 0 {
            lengths.append(parsed)
        }
        return lengths.max()
    }

    static func parseRetryAfter(_ headerValue: String?, now: Date = Date()) -> TimeInterval? {
        guard let trimmed = headerValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        if let seconds = TimeInterval(trimmed), seconds.isFinite {
            return max(0, seconds)
        }

        return Self.httpDateFormatters.withLockUnchecked { formatters in
            for formatter in formatters {
                if let date = formatter.date(from: trimmed) {
                    return max(0, date.timeIntervalSince(now))
                }
            }
            return nil
        }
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

    private struct RawTrackTuple: Equatable {
        let title: String
        let artist: String
        let album: String
        let roundedDuration: Int
    }

    private let media: MediaRemoteController
    private let cache: LyricsCache
    private let client: LRCLIBClient
    private var cancellables = Set<AnyCancellable>()
    private var fetchTask: Task<Void, Never>?
    private var lastObservedTrackTuple: RawTrackTuple?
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
        guard media.canTransport else { return }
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
            if currentTrackKey != nil || phase != .idle || lastObservedTrackTuple != nil {
                fetchTask?.cancel()
                fetchTask = nil
                currentTrackKey = nil
                lastObservedTrackTuple = nil
                phase = .idle
                activeIndex = nil
            }
            return
        }

        let rawTuple = RawTrackTuple(
            title: state.title,
            artist: state.artist,
            album: state.album,
            roundedDuration: LyricsTrackKey.sanitizedDurationSeconds(state.duration)
        )
        if rawTuple == lastObservedTrackTuple && currentTrackKey != nil {
            updateActiveLine(at: state.elapsedTime)
            return
        }
        lastObservedTrackTuple = rawTuple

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
            lastObservedTrackTuple = nil
            phase = .idle
            activeIndex = nil
            return
        }

        let roundedDuration = LyricsTrackKey.sanitizedDurationSeconds(state.duration)
        lastObservedTrackTuple = RawTrackTuple(
            title: state.title,
            artist: state.artist,
            album: state.album,
            roundedDuration: roundedDuration
        )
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
                // Avoid negative-caching transient zero/uninitialized durations before player metadata settles.
                if track != nil || roundedDuration > 0 {
                    cache.store(track, for: key)
                }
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
