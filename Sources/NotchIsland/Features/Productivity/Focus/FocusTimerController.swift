import AppKit
import Darwin
import Foundation

enum FocusMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case focus
    case shortBreak
    case longBreak
    case stopwatch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        case .stopwatch: "Stopwatch"
        }
    }

    var symbol: String {
        switch self {
        case .focus: "target"
        case .shortBreak: "cup.and.saucer.fill"
        case .longBreak: "leaf.fill"
        case .stopwatch: "stopwatch.fill"
        }
    }

    var isCountdown: Bool {
        self != .stopwatch
    }

    var defaultDurationSeconds: Int {
        switch self {
        case .focus: 25 * 60
        case .shortBreak: 5 * 60
        case .longBreak: 15 * 60
        case .stopwatch: 0
        }
    }
}

struct FocusSessionRecord: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var mode: FocusMode
    var durationSeconds: Int
    var completedAt: Date

    init(
        id: UUID = UUID(),
        mode: FocusMode,
        durationSeconds: Int,
        completedAt: Date
    ) {
        self.id = id
        self.mode = mode
        self.durationSeconds = durationSeconds
        self.completedAt = completedAt
    }
}

struct FocusDayBucket: Identifiable, Equatable, Sendable {
    var id: Date
    var day: Date
    var label: String
    var minutes: Int
}

struct FocusPreset: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var minutes: Int
    var mode: FocusMode

    static let focus25 = FocusPreset(id: "focus-25", title: "Focus", minutes: 25, mode: .focus)
    static let shortBreak5 = FocusPreset(id: "break-5", title: "Break", minutes: 5, mode: .shortBreak)
    static let longBreak15 = FocusPreset(id: "break-15", title: "Long Break", minutes: 15, mode: .longBreak)
    static let deepWork50 = FocusPreset(id: "deep-50", title: "Deep Work", minutes: 50, mode: .focus)

    static let all: [FocusPreset] = [
        .focus25,
        .shortBreak5,
        .longBreak15,
        .deepWork50
    ]
}

/// Native Pomodoro & Stopwatch engine backed by wall-clock timestamps.
/// Zero background polling timers while idle or paused; only a single sleeping
/// completion `Task` exists while a countdown is actively running.
@MainActor
final class FocusTimerController: ObservableObject {
    static let customMinuteRange: ClosedRange<Int> = 1...180
    private static let maxHistoryRecords = 500
    private static let focusSessionsPerLongBreak = 4

    @Published private(set) var mode: FocusMode = .focus
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var targetDurationSeconds: Int = FocusMode.focus.defaultDurationSeconds
    @Published private(set) var remainingSeconds: TimeInterval = TimeInterval(FocusMode.focus.defaultDurationSeconds)
    @Published private(set) var stopwatchElapsed: TimeInterval = 0
    @Published private(set) var laps: [TimeInterval] = []
    @Published private(set) var completedFocusInCycle: Int = 0
    @Published var autoCycle: Bool = true
    @Published var playCompletionSound: Bool = true
    @Published private(set) var history: [FocusSessionRecord] = []

    /// Invoked after a countdown finishes, with the completed mode and its duration in seconds.
    var onComplete: ((FocusMode, Int) -> Void)?

    private let resolvedStorageURL: URL
    private let now: () -> Date
    private let calendar: Calendar

    private var endDate: Date?
    private var stopwatchStartDate: Date?
    private var stopwatchAccumulated: TimeInterval = 0
    nonisolated(unsafe) private var completionTask: Task<Void, Never>?

    init(
        storageURL: URL? = nil,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.resolvedStorageURL = storageURL ?? Self.defaultStorageURL()
        self.now = now
        self.calendar = calendar
        loadHistory()
    }

    deinit {
        completionTask?.cancel()
        completionTask = nil
    }

    // MARK: - Derived State

    var progress: Double {
        guard mode.isCountdown, targetDurationSeconds > 0 else { return 0 }
        let elapsed = TimeInterval(targetDurationSeconds) - remainingSeconds
        return min(1.0, max(0.0, elapsed / TimeInterval(targetDurationSeconds)))
    }

    var currentStreakDays: Int {
        Self.computeStreak(records: history, now: now(), calendar: calendar)
    }

    var todayFocusMinutes: Int {
        let currentDay = now()
        let totalSeconds = history.reduce(0) { sum, record in
            guard record.mode == .focus,
                  record.durationSeconds > 0,
                  calendar.isDate(record.completedAt, inSameDayAs: currentDay) else {
                return sum
            }
            return sum + record.durationSeconds
        }
        return totalSeconds / 60
    }

    /// Side-effect-free remaining seconds suitable for SwiftUI `TimelineView` reads.
    func displayedRemainingSeconds(at date: Date? = nil) -> TimeInterval {
        guard mode.isCountdown else { return 0 }
        guard isRunning, let endDate else { return remainingSeconds }
        let reference = date ?? now()
        return max(0, endDate.timeIntervalSince(reference))
    }

    /// Side-effect-free stopwatch elapsed seconds suitable for SwiftUI `TimelineView` reads.
    func displayedStopwatchElapsed(at date: Date? = nil) -> TimeInterval {
        guard mode == .stopwatch else { return 0 }
        guard isRunning, let start = stopwatchStartDate else { return stopwatchAccumulated }
        let reference = date ?? now()
        return stopwatchAccumulated + max(0, reference.timeIntervalSince(start))
    }

    func sevenDayBuckets() -> [FocusDayBucket] {
        let today = calendar.startOfDay(for: now())
        var secondsByDay: [Date: Int] = [:]
        for record in history where record.mode == .focus && record.durationSeconds > 0 {
            let day = calendar.startOfDay(for: record.completedAt)
            secondsByDay[day, default: 0] += record.durationSeconds
        }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE"

        var buckets: [FocusDayBucket] = []
        buckets.reserveCapacity(7)
        for offset in stride(from: -6, through: 0, by: 1) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let start = calendar.startOfDay(for: day)
            buckets.append(FocusDayBucket(
                id: start,
                day: start,
                label: formatter.string(from: start),
                minutes: (secondsByDay[start] ?? 0) / 60
            ))
        }
        return buckets
    }

    // MARK: - Controls

    func startPreset(_ preset: FocusPreset) {
        if preset.mode == .stopwatch {
            startStopwatch()
        } else {
            startCustom(minutes: preset.minutes, mode: preset.mode)
        }
    }

    func startCustom(minutes: Int, mode: FocusMode = .focus) {
        if mode == .stopwatch {
            startStopwatch()
            return
        }
        cancelCompletionTask()
        let clampedMinutes = min(Self.customMinuteRange.upperBound, max(Self.customMinuteRange.lowerBound, minutes))
        let duration = clampedMinutes * 60

        self.mode = mode
        targetDurationSeconds = duration
        remainingSeconds = TimeInterval(duration)
        stopwatchStartDate = nil
        stopwatchAccumulated = 0
        stopwatchElapsed = 0
        laps = []

        endDate = now().addingTimeInterval(TimeInterval(duration))
        isRunning = true
        scheduleCompletionTask(after: TimeInterval(duration))
    }

    func startStopwatch() {
        cancelCompletionTask()
        mode = .stopwatch
        targetDurationSeconds = 0
        remainingSeconds = 0
        endDate = nil
        stopwatchAccumulated = 0
        stopwatchElapsed = 0
        laps = []
        stopwatchStartDate = now()
        isRunning = true
    }

    func recordLap() {
        guard mode == .stopwatch else { return }
        let elapsed = displayedStopwatchElapsed()
        guard isRunning || elapsed > 0 else { return }
        stopwatchElapsed = elapsed
        laps.append(elapsed)
    }

    func togglePlayPause() {
        if isRunning {
            pause()
        } else {
            resume()
        }
    }

    func pause() {
        guard isRunning else { return }
        let current = now()
        if mode == .stopwatch {
            if let start = stopwatchStartDate {
                stopwatchAccumulated += max(0, current.timeIntervalSince(start))
            }
            stopwatchElapsed = stopwatchAccumulated
            stopwatchStartDate = nil
            isRunning = false
        } else {
            cancelCompletionTask()
            if let endDate {
                remainingSeconds = max(0, endDate.timeIntervalSince(current))
            }
            endDate = nil
            isRunning = false
        }
    }

    func resume() {
        guard !isRunning else { return }
        let current = now()
        if mode == .stopwatch {
            stopwatchStartDate = current
            isRunning = true
        } else {
            if remainingSeconds <= 0 {
                let fallback = targetDurationSeconds > 0 ? targetDurationSeconds : mode.defaultDurationSeconds
                targetDurationSeconds = max(60, fallback)
                remainingSeconds = TimeInterval(targetDurationSeconds)
            }
            endDate = current.addingTimeInterval(remainingSeconds)
            isRunning = true
            scheduleCompletionTask(after: remainingSeconds)
        }
    }

    func reset() {
        cancelCompletionTask()
        isRunning = false
        endDate = nil
        stopwatchStartDate = nil
        stopwatchAccumulated = 0
        stopwatchElapsed = 0
        laps = []
        if mode.isCountdown {
            remainingSeconds = TimeInterval(targetDurationSeconds)
        } else {
            remainingSeconds = 0
        }
    }

    func skipToNextPhase() {
        cancelCompletionTask()
        isRunning = false
        endDate = nil
        stopwatchStartDate = nil
        stopwatchAccumulated = 0
        stopwatchElapsed = 0
        laps = []

        let previousMode = mode
        let next = Self.nextMode(after: previousMode, completedFocusCount: completedFocusInCycle)
        if previousMode == .longBreak {
            completedFocusInCycle = 0
        }
        mode = next
        targetDurationSeconds = next.defaultDurationSeconds
        remainingSeconds = TimeInterval(next.defaultDurationSeconds)
    }

    func syncDisplayedTime() {
        if mode == .stopwatch {
            stopwatchElapsed = displayedStopwatchElapsed()
        } else if isRunning, let endDate {
            let left = max(0, endDate.timeIntervalSince(now()))
            remainingSeconds = left
            if left <= 0 {
                completeCurrentCountdown()
            }
        }
    }

    func completeIfDue() {
        guard isRunning, mode.isCountdown, let endDate else { return }
        if now() >= endDate {
            completeCurrentCountdown()
        }
    }

    // MARK: - Pure Helpers

    static func nextMode(after current: FocusMode, completedFocusCount: Int) -> FocusMode {
        switch current {
        case .focus:
            return (completedFocusCount > 0 && completedFocusCount % focusSessionsPerLongBreak == 0)
                ? .longBreak
                : .shortBreak
        case .shortBreak, .longBreak, .stopwatch:
            return .focus
        }
    }

    static func computeStreak(
        records: [FocusSessionRecord],
        now: Date,
        calendar: Calendar = .current
    ) -> Int {
        let focusDays = Set(
            records
                .filter { $0.mode == .focus && $0.durationSeconds > 0 }
                .map { calendar.startOfDay(for: $0.completedAt) }
        )
        guard !focusDays.isEmpty else { return 0 }

        let today = calendar.startOfDay(for: now)
        let anchor: Date
        if focusDays.contains(today) {
            anchor = today
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: today),
                  focusDays.contains(yesterday) {
            anchor = yesterday
        } else {
            return 0
        }

        var streak = 0
        var cursor: Date? = anchor
        while let day = cursor, focusDays.contains(day) {
            streak += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: day)
        }
        return streak
    }

    // MARK: - Completion & Scheduling

    private func scheduleCompletionTask(after delay: TimeInterval) {
        cancelCompletionTask()
        let wait = max(0, delay)
        completionTask = Task { @MainActor [weak self] in
            if wait > 0 {
                try? await Task.sleep(for: .seconds(wait))
            }
            guard !Task.isCancelled, let self else { return }
            self.completeIfDue()
        }
    }

    private func cancelCompletionTask() {
        completionTask?.cancel()
        completionTask = nil
    }

    private func completeCurrentCountdown() {
        cancelCompletionTask()
        endDate = nil
        isRunning = false
        remainingSeconds = 0

        let completedMode = mode
        let completedDuration = targetDurationSeconds
        let record = FocusSessionRecord(
            mode: completedMode,
            durationSeconds: completedDuration,
            completedAt: now()
        )
        history.append(record)
        if history.count > Self.maxHistoryRecords {
            history.removeFirst(history.count - Self.maxHistoryRecords)
        }
        saveHistory()

        if completedMode == .focus {
            completedFocusInCycle += 1
        } else if completedMode == .longBreak {
            completedFocusInCycle = 0
        }

        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        if playCompletionSound {
            NSSound(named: "Glass")?.play()
        }
        onComplete?(completedMode, completedDuration)

        if autoCycle {
            let next = Self.nextMode(after: completedMode, completedFocusCount: completedFocusInCycle)
            mode = next
            targetDurationSeconds = next.defaultDurationSeconds
            remainingSeconds = TimeInterval(next.defaultDurationSeconds)
        } else {
            remainingSeconds = TimeInterval(targetDurationSeconds)
        }
    }

    // MARK: - Persistence (Atomic 0600 JSON)

    private static func defaultStorageURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("NotchIsland", isDirectory: true)
            .appendingPathComponent("focus-history.json")
    }

    private func loadHistory() {
        guard FileManager.default.fileExists(atPath: resolvedStorageURL.path),
              let data = try? Data(contentsOf: resolvedStorageURL) else {
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([FocusSessionRecord].self, from: data) {
            history = Array(decoded.suffix(Self.maxHistoryRecords))
        }
    }

    private func saveHistory() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(history) else { return }

        let dir = resolvedStorageURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return
        }

        let tempURL = dir.appendingPathComponent(".\(resolvedStorageURL.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = Darwin.open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }

        let wroteAll: Bool = data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return true }
            var offset = 0
            var remaining = rawBuffer.count
            while remaining > 0 {
                let written = Darwin.write(fd, base.advanced(by: offset), remaining)
                if written < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                offset += written
                remaining -= written
            }
            return true
        }
        let closed = Darwin.close(fd) == 0

        guard wroteAll, closed else {
            try? FileManager.default.removeItem(at: tempURL)
            return
        }

        do {
            if FileManager.default.fileExists(atPath: resolvedStorageURL.path) {
                _ = try FileManager.default.replaceItemAt(resolvedStorageURL, withItemAt: tempURL)
            } else {
                try FileManager.default.moveItem(at: tempURL, to: resolvedStorageURL)
            }
            _ = Darwin.chmod(resolvedStorageURL.path, 0o600)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
        }
    }
}
