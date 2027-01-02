import AppKit
import Combine
import Darwin
import Foundation
import SQLite3

struct ClockReading: Equatable, Sendable {
    let seconds: Int
    let paused: Bool
    var stopwatch = false
    var duration: Double = 0
    var fraction: CGFloat? {
        guard !stopwatch, duration > 0, duration.isFinite else { return nil }
        return min(1, max(0, Double(seconds) / duration))
    }
    static let maxStopwatchPlistBytes = 1 * 1024 * 1024

    static func stopwatchReading(url: URL, now: Date = Date()) -> ClockReading? {
        guard let data = readBoundedData(from: url, maxBytes: maxStopwatchPlistBytes),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let group = plist["MTStopwatches"] as? [String: Any],
              let items = group["MTStopwatches"] as? [[String: Any]],
              let item = items.first?["$MTStopwatch"] as? [String: Any],
              let state = item["MTStopwatchState"] as? Int, [1,2].contains(state),
              let offset = item["MTStopwatchOffset"] as? Double, offset.isFinite else { return nil }
        let paused = state == 1
        let start = item["MTStopwatchStartDate"] as? Date ?? now
        let elapsed = offset + (paused ? 0 : max(0, now.timeIntervalSince(start)))
        guard elapsed.isFinite, elapsed >= 0, elapsed < 31536000, !paused || elapsed > 0 else { return nil }
        return ClockReading(seconds: Int(elapsed), paused: paused, stopwatch: true)
    }

    private static func readBoundedData(from url: URL, maxBytes: Int) -> Data? {
        guard url.isFileURL else { return nil }
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size >= 0,
              info.st_size <= Int64(maxBytes) else { return nil }
        var data = Data()
        data.reserveCapacity(Int(info.st_size))
        var buffer = [UInt8](repeating: 0, count: min(16_384, max(1, maxBytes + 1)))
        while true {
            let count = buffer.withUnsafeMutableBytes { raw in
                Darwin.read(fd, raw.baseAddress, raw.count)
            }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }
            if data.count + count > maxBytes { return nil }
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }

    var text: String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // Clock's private storage format can change. Read only timer fields and
    // parse property lists as data, without instantiating archived classes.
    static func read(path: String, now: Date = Date()) -> ClockReading? {
        try? snapshot(path: path, now: now)
    }

    enum ReadError: Error { case unavailable }

    // An unreadable database is not evidence that a timer was cancelled.
    static func snapshot(path: String, now: Date = Date()) throws -> ClockReading? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw ReadError.unavailable }
        sqlite3_busy_timeout(db, 100)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql = "SELECT ZSTATE,ZFIRETIME,ZLASTMODIFIEDDATE,ZDURATION FROM ZMTCDTIMER WHERE ZSTATE IN (3,2) AND ZDISMISSEDDATE IS NULL ORDER BY ZSTATE DESC"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw ReadError.unavailable }
        var best: ClockReading?
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else { throw ReadError.unavailable }
            let paused = sqlite3_column_int(statement, 0) == 2
            if paused && best?.paused == false { break }
            var interval: Double?
            if let ptr = sqlite3_column_blob(statement, 1) {
                let data = Data(bytes: ptr, count: Int(sqlite3_column_bytes(statement, 1)))
                if let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                   let objects = dict["$objects"] as? [Any] {
                    for case let entry as [String: Any] in objects {
                        if paused, let left = entry["MTTimerTimeInterval"] as? NSNumber { interval = left.doubleValue }
                        if !paused, let date = entry["NS.time"] as? NSNumber { interval = date.doubleValue - now.timeIntervalSinceReferenceDate }
                    }
                }
            }
            if interval == nil && !paused {
                interval = sqlite3_column_double(statement, 2) + sqlite3_column_double(statement, 3) - now.timeIntervalSinceReferenceDate
            }
            guard let left = interval, left.isFinite else { throw ReadError.unavailable }
            guard left > 0, left <= 604800 else { continue }
            let value = ClockReading(seconds: Int(ceil(left)), paused: paused, duration: sqlite3_column_double(statement, 3))
            if value.seconds < (best?.seconds ?? Int.max) { best = value }
        }
        return best
    }
}

@MainActor
final class ClockActivity: ObservableObject {
    private enum OptimisticOverride {
        case running(deadline: Date, duration: Double, expiresAt: Date)
        case paused(seconds: Int, duration: Double, expiresAt: Date)
        case cleared(expiresAt: Date)

        var expiresAt: Date {
            switch self {
            case .running(_, _, let date), .paused(_, _, let date), .cleared(let date): return date
            }
        }
    }

    @Published private(set) var current: ClockReading?
    private var realReading: ClockReading?
    private var optimistic: OptimisticOverride?
    private var issued = 0
    private var completed = 0
    private let worker = DispatchQueue(label: "NotchIsland.Clock", qos: .userInitiated)
    nonisolated(unsafe) private var sources: [DispatchSourceFileSystemObject] = []
    nonisolated(unsafe) private var poll: DispatchSourceTimer?
    private var powerLifecycle: SystemPowerLifecycle?
    private var invalidThrough = 0
    private var reading = false
    private var pending = false
    private let path: String
    private let preferences: URL
    init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        distributedCenter: NotificationCenter = DistributedNotificationCenter.default()
    ) {
        path = home.appendingPathComponent("Library/Group Containers/group.com.apple.mobiletimerd/local.sqlite").path
        preferences = home.appendingPathComponent("Library/Preferences/com.apple.mobiletimerd.plist")
        watchFiles()
        startPolling(immediately: true)
        powerLifecycle = SystemPowerLifecycle(
            workspaceCenter: workspaceCenter,
            distributedCenter: distributedCenter
        ) { [weak self] suspended in
            guard let self else { return }
            if suspended {
                // A database read queued before sleep can finish after the
                // watcher is suspended. Only accept newer explicit refreshes.
                invalidThrough = issued
                pending = false
                stopPolling()
            } else {
                refresh()
                startPolling(immediately: false)
            }
        }
    }

    private func startPolling(immediately: Bool) {
        guard poll == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        let interval: DispatchTimeInterval = current == nil ? .seconds(1) : .milliseconds(250)
        let deadline: DispatchTime = immediately ? .now() : .now() + interval
        timer.schedule(deadline: deadline, repeating: interval, leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in
            guard let self, powerLifecycle?.isSuspended != true else { return }
            refresh()
        }
        timer.resume()
        poll = timer
    }

    private func stopPolling() {
        poll?.cancel()
        poll = nil
    }

    private func watchFiles() {
        sources.forEach { $0.cancel() }
        sources.removeAll()
        for file in [path, path + "-wal", (path as NSString).deletingLastPathComponent] {
            let fd = open(file, O_EVTONLY | O_CLOEXEC)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                eventMask: [.write, .extend, .rename, .delete], queue: .main)
            source.setCancelHandler { close(fd) }
            let directory = !file.hasSuffix(".sqlite") && !file.hasSuffix("-wal")
            source.setEventHandler { [weak self, weak source] in
                guard let self else { return }
                if directory, let source {
                    let events = source.data
                    if !events.isDisjoint(with: [.rename, .delete]) {
                        self.watchFiles()
                    }
                }
                guard self.powerLifecycle?.isSuspended != true else { return }
                self.refresh()
            }
            sources.append(source)
            source.resume()
        }
    }

    func applyOptimistic(_ command: ClockCommand, minutes: Int, now: Date = Date()) {
        let ttl: TimeInterval = 5.0
        switch command {
        case .start:
            let duration = Double(minutes * 60)
            optimistic = .running(deadline: now.addingTimeInterval(duration), duration: duration, expiresAt: now.addingTimeInterval(ttl))
        case .pause:
            if let existing = current, !existing.stopwatch {
                optimistic = .paused(seconds: existing.seconds, duration: existing.duration, expiresAt: now.addingTimeInterval(ttl))
            }
        case .resume:
            if let existing = current, !existing.stopwatch {
                optimistic = .running(deadline: now.addingTimeInterval(Double(existing.seconds)), duration: existing.duration, expiresAt: now.addingTimeInterval(ttl))
            }
        case .reset:
            optimistic = .cleared(expiresAt: now.addingTimeInterval(ttl))
        }
        syncCurrent(now: now)
    }

    func clearOptimistic() {
        optimistic = nil
        syncCurrent()
    }

    // Reject in-flight reads that started before the command was delivered.
    func waitForConfirmation(_ command: ClockCommand, attempts: Int = 70) async -> Bool {
        let baseline = issued
        for i in 0..<attempts {
            if completed > baseline && command.confirmed(realReading) { return true }
            if i < 20 { refresh() }
            do { try await Task.sleep(for: .milliseconds(75)) }
            catch { return false }
        }
        return completed > baseline && command.confirmed(realReading)
    }

    private func syncCurrent(now: Date = Date()) {
        let next = resolveCurrent(now: now)
        // File notifications still trigger immediate reads between fallback polls.
        if (current == nil) != (next == nil) {
            let interval: DispatchTimeInterval = next == nil ? .seconds(1) : .milliseconds(250)
            poll?.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(20))
        }
        if current != next { current = next }
    }

    private func resolveCurrent(now: Date) -> ClockReading? {
        guard let optimistic else { return realReading }
        if now >= optimistic.expiresAt {
            self.optimistic = nil
            return realReading
        }

        let timer = realReading?.stopwatch == true ? nil : realReading
        switch optimistic {
        case .running(let deadline, let duration, _):
            if let timer, !timer.paused, abs(timer.duration - duration) < 1 {
                self.optimistic = nil
                return realReading
            }
            let remaining = max(1, Int(ceil(deadline.timeIntervalSince(now))))
            return ClockReading(seconds: remaining, paused: false, duration: duration)
        case .paused(let seconds, let duration, _):
            if let timer, timer.paused {
                self.optimistic = nil
                return realReading
            }
            return ClockReading(seconds: seconds, paused: true, duration: duration)
        case .cleared:
            if timer == nil {
                self.optimistic = nil
                return realReading
            }
            return nil
        }
    }

    func refresh() {
        guard !reading else { pending = true; return }
        reading = true
        issued += 1
        let request = issued
        worker.async { [weak self, path, preferences] in
            let result = Result { try ClockReading.snapshot(path: path) }
            let watch = ClockReading.stopwatchReading(url: preferences)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                reading = false
                defer {
                    if pending { pending = false; refresh() }
                }
                guard request > invalidThrough else { return }
                if case .success(let timer) = result {
                    completed = request
                    realReading = timer ?? watch
                } else if realReading?.stopwatch != false {
                    realReading = watch
                }
                syncCurrent()
            }
        }
    }

    deinit {
        poll?.cancel()
        sources.forEach { $0.cancel() }
    }
}
