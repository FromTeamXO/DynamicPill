import Foundation
import Testing
@testable import NotchIsland

private final class MutableTestClock: @unchecked Sendable {
    var current: Date

    init(_ start: Date) {
        self.current = start
    }

    func advance(by seconds: TimeInterval) {
        current = current.addingTimeInterval(seconds)
    }
}

@Suite("Wave 1 — FocusTimerController")
@MainActor
struct FocusTimerControllerTests {
    @Test("Countdown tracks injected clock and preserves state across pause/resume")
    func countdownPauseResume() throws {
        let dir = try makeTempDirectory(prefix: "focus-countdown")
        defer { try? FileManager.default.removeItem(at: dir) }
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_750_000_000))
        let timer = FocusTimerController(
            storageURL: dir.appendingPathComponent("focus.json"),
            now: { clock.current }
        )
        timer.playCompletionSound = false

        timer.startPreset(.focus25)
        #expect(timer.isRunning == true)
        #expect(timer.displayedRemainingSeconds() == 1500)

        clock.advance(by: 120)
        #expect(timer.displayedRemainingSeconds() == 1380)

        timer.pause()
        #expect(timer.isRunning == false)
        #expect(timer.remainingSeconds == 1380)

        clock.advance(by: 300)
        #expect(timer.displayedRemainingSeconds() == 1380)

        timer.resume()
        #expect(timer.isRunning == true)
        clock.advance(by: 80)
        #expect(timer.displayedRemainingSeconds() == 1300)
        timer.reset()
        #expect(timer.isRunning == false)
        #expect(timer.remainingSeconds == 1500)
    }

    @Test("Completion fires callback, persists history with 0600 permissions, and advances mode")
    func completionAndHistoryPersistence() throws {
        let dir = try makeTempDirectory(prefix: "focus-complete")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("focus-history.json")
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_750_000_000))
        let timer = FocusTimerController(storageURL: storeURL, now: { clock.current })
        timer.playCompletionSound = false

        var completedEvents: [(FocusMode, Int)] = []
        timer.onComplete = { mode, duration in
            completedEvents.append((mode, duration))
        }

        timer.startCustom(minutes: 25, mode: .focus)
        clock.advance(by: 25 * 60)
        timer.completeIfDue()

        #expect(completedEvents.count == 1)
        #expect(completedEvents[0].0 == .focus)
        #expect(completedEvents[0].1 == 1500)
        #expect(timer.mode == .shortBreak)
        #expect(timer.history.count == 1)
        #expect(timer.completedFocusInCycle == 1)
        #expect(try posixPermissions(at: storeURL) == 0o600)

        let reloaded = FocusTimerController(storageURL: storeURL, now: { clock.current })
        #expect(reloaded.history.count == 1)
        #expect(reloaded.todayFocusMinutes == 25)
    }

    @Test("Stopwatch tracks elapsed time and lap splits across pause/resume")
    func stopwatchAndLaps() throws {
        let dir = try makeTempDirectory(prefix: "focus-stopwatch")
        defer { try? FileManager.default.removeItem(at: dir) }
        let clock = MutableTestClock(Date(timeIntervalSince1970: 1_750_000_000))
        let timer = FocusTimerController(storageURL: dir.appendingPathComponent("focus.json"), now: { clock.current })

        timer.startStopwatch()
        #expect(timer.mode == .stopwatch)
        clock.advance(by: 12.5)
        timer.recordLap()
        clock.advance(by: 7.5)
        timer.pause()
        clock.advance(by: 30)
        #expect(timer.displayedStopwatchElapsed() == 20.0)

        timer.resume()
        clock.advance(by: 5.0)
        timer.recordLap()
        #expect(timer.laps == [12.5, 25.0])
        timer.reset()
        #expect(timer.laps.isEmpty)
        #expect(timer.displayedStopwatchElapsed() == 0)
    }

    @Test("nextMode, computeStreak, and sevenDayBuckets calculate accurately")
    func modeCycleStreakAndBuckets() throws {
        #expect(FocusTimerController.nextMode(after: .focus, completedFocusCount: 1) == .shortBreak)
        #expect(FocusTimerController.nextMode(after: .focus, completedFocusCount: 3) == .shortBreak)
        #expect(FocusTimerController.nextMode(after: .focus, completedFocusCount: 4) == .longBreak)
        #expect(FocusTimerController.nextMode(after: .shortBreak, completedFocusCount: 2) == .focus)
        #expect(FocusTimerController.nextMode(after: .longBreak, completedFocusCount: 0) == .focus)
        #expect(FocusTimerController.nextMode(after: .stopwatch, completedFocusCount: 0) == .focus)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12))!
        func daysAgo(_ n: Int) -> Date {
            calendar.date(byAdding: .day, value: -n, to: today)!
        }

        let consecutive = [
            FocusSessionRecord(mode: .focus, durationSeconds: 1500, completedAt: daysAgo(0)),
            FocusSessionRecord(mode: .focus, durationSeconds: 1800, completedAt: daysAgo(1)),
            FocusSessionRecord(mode: .focus, durationSeconds: 900, completedAt: daysAgo(2)),
            FocusSessionRecord(mode: .shortBreak, durationSeconds: 300, completedAt: daysAgo(3))
        ]
        #expect(FocusTimerController.computeStreak(records: consecutive, now: today, calendar: calendar) == 3)

        let missingToday = [
            FocusSessionRecord(mode: .focus, durationSeconds: 1500, completedAt: daysAgo(1)),
            FocusSessionRecord(mode: .focus, durationSeconds: 1500, completedAt: daysAgo(2))
        ]
        #expect(FocusTimerController.computeStreak(records: missingToday, now: today, calendar: calendar) == 2)

        let withGap = [
            FocusSessionRecord(mode: .focus, durationSeconds: 1500, completedAt: daysAgo(0)),
            FocusSessionRecord(mode: .focus, durationSeconds: 1500, completedAt: daysAgo(2))
        ]
        #expect(FocusTimerController.computeStreak(records: withGap, now: today, calendar: calendar) == 1)

        let stale = [FocusSessionRecord(mode: .focus, durationSeconds: 1500, completedAt: daysAgo(3))]
        #expect(FocusTimerController.computeStreak(records: stale, now: today, calendar: calendar) == 0)

        let dir = try makeTempDirectory(prefix: "focus-buckets")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("history.json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(consecutive).write(to: storeURL)

        let timer = FocusTimerController(storageURL: storeURL, now: { today }, calendar: calendar)
        let buckets = timer.sevenDayBuckets()
        #expect(buckets.count == 7)
        #expect(buckets.last?.minutes == 25)
        #expect(buckets[5].minutes == 30)
        #expect(buckets[4].minutes == 15)
        #expect(buckets[3].minutes == 0) // short break ignored
    }
}
