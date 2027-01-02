import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

private actor ShortcutCommandLog {
    private(set) var calls: [[String]] = []
    private var nextResult: Result<ProcessRunner.Output, Error>

    init(
        defaultOutput: ProcessRunner.Output = ProcessRunner.Output(
            exitCode: 0,
            terminationReason: .exit,
            stdout: Data(),
            stderr: Data()
        )
    ) {
        self.nextResult = .success(defaultOutput)
    }

    func setNextOutput(_ output: ProcessRunner.Output) {
        nextResult = .success(output)
    }

    func recordAndReturn(_ args: [String]) throws -> ProcessRunner.Output {
        calls.append(args)
        return try nextResult.get()
    }

    func recordedCalls() -> [[String]] {
        calls
    }
}

private final class MutableTestClock: @unchecked Sendable {
    var current: Date

    init(_ start: Date) {
        self.current = start
    }

    func advance(by seconds: TimeInterval) {
        current = current.addingTimeInterval(seconds)
    }
}

private func makeTempDirectory(prefix: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func posixPermissions(at url: URL) throws -> Int {
    let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attrs[.posixPermissions] as? NSNumber)?.intValue ?? -1
}

private func makeTestDefaults(_ prefix: String) -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.dev.NotchIsland.tests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (suiteName, defaults)
}

@Suite("Wave 1 — TeleprompterController")
@MainActor
struct TeleprompterControllerTests {
    @Test("Seeds welcome script and supports CRUD with 0600 persistence")
    func scriptCRUDAndPersistence() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("scripts.json")

        let controller = TeleprompterController(storageURL: storeURL)
        #expect(controller.scripts.count == 1)
        #expect(controller.selectedScript?.title == "Welcome Script")

        let added = controller.addScript(title: "  Keynote Intro  ", body: "Hello everyone.")
        #expect(added.title == "Keynote Intro")
        #expect(controller.selectedScriptID == added.id)
        #expect(controller.scripts.count == 2)
        #expect(try posixPermissions(at: storeURL) == 0o600)

        controller.updateScript(id: added.id, title: "Updated Intro", body: "Welcome aboard.")
        #expect(controller.selectedScript?.title == "Updated Intro")
        #expect(controller.selectedScript?.body == "Welcome aboard.")

        let reloaded = TeleprompterController(storageURL: storeURL)
        #expect(reloaded.scripts.count == 2)
        #expect(reloaded.scripts.first?.title == "Updated Intro")
        #expect(reloaded.scripts.first?.body == "Welcome aboard.")

        reloaded.deleteScript(id: added.id)
        #expect(reloaded.scripts.count == 1)
        #expect(reloaded.selectedScript?.title == "Welcome Script")
    }

    @Test("Clamps parameters, non-finite inputs, and 100 KB UTF-8 body safely")
    func clampingAndBodyLimit() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter-clamp")
        defer { try? FileManager.default.removeItem(at: dir) }
        let controller = TeleprompterController(storageURL: dir.appendingPathComponent("scripts.json"))

        #expect(TeleprompterController.clampedSpeed(10) == 60)
        #expect(TeleprompterController.clampedSpeed(900) == 320)
        #expect(TeleprompterController.clampedSpeed(.nan) == 145)
        #expect(TeleprompterController.clampedFontSize(8) == 14)
        #expect(TeleprompterController.clampedFontSize(60) == 28)
        #expect(TeleprompterController.clampedWidth(100) == 280)
        #expect(TeleprompterController.clampedWidth(999) == 560)
        #expect(TeleprompterController.clampedHeight(20) == 96)
        #expect(TeleprompterController.clampedHeight(500) == 220)
        #expect(TeleprompterController.clampedOpacity(0.1) == 0.55)
        #expect(TeleprompterController.clampedOpacity(1.5) == 0.98)

        controller.speedWPM = 500
        controller.fontSize = 40
        controller.panelWidth = 10
        controller.panelHeight = 900
        controller.opacity = 2.0
        #expect(controller.speedWPM == 320)
        #expect(controller.fontSize == 28)
        #expect(controller.panelWidth == 280)
        #expect(controller.panelHeight == 220)
        #expect(controller.opacity == 0.98)

        let hugeEmoji = String(repeating: "🎙", count: 30_000) // 120 KB UTF-8
        let script = controller.addScript(title: "Long", body: hugeEmoji)
        #expect(script.body.utf8.count <= TeleprompterController.maxBodyBytes)
        #expect(script.body.utf8.count % 4 == 0)
    }

    @Test("advanceOffset scales linearly and guards invalid elapsed values")
    func advanceOffsetMath() {
        let base = TeleprompterController.advanceOffset(current: 10, elapsed: 2, speedWPM: 150, fontSize: 18)
        let doubledSpeed = TeleprompterController.advanceOffset(current: 10, elapsed: 2, speedWPM: 300, fontSize: 18)
        #expect(base > 10)
        #expect(abs((doubledSpeed - 10) - 2 * (base - 10)) < 0.001)

        #expect(TeleprompterController.advanceOffset(current: 24, elapsed: 0, speedWPM: 150, fontSize: 18) == 24)
        #expect(TeleprompterController.advanceOffset(current: 24, elapsed: -5, speedWPM: 150, fontSize: 18) == 24)
        #expect(TeleprompterController.advanceOffset(current: 24, elapsed: .nan, speedWPM: 150, fontSize: 18) == 24)
        #expect(TeleprompterController.advanceOffset(current: .nan, elapsed: .infinity, speedWPM: 150, fontSize: 18) == 0)
    }

    @Test("Visibility, scrolling, reset, and nudge state transitions behave cleanly")
    func visibilityAndScrollControls() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter-state")
        defer { try? FileManager.default.removeItem(at: dir) }
        let controller = TeleprompterController(storageURL: dir.appendingPathComponent("scripts.json"))

        #expect(controller.isVisible == false)
        controller.toggleScroll()
        #expect(controller.isScrolling == false)

        controller.toggleVisibility()
        #expect(controller.isVisible == true)
        controller.toggleScroll()
        #expect(controller.isScrolling == true)

        controller.nudge(lines: 2)
        #expect(controller.scrollOffset > 0)
        controller.nudge(lines: -100)
        #expect(controller.scrollOffset == 0)

        controller.nudge(lines: 3)
        controller.resetPosition()
        #expect(controller.scrollOffset == 0)

        controller.toggleVisibility()
        #expect(controller.isVisible == false)
        #expect(controller.isScrolling == false)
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

@Suite("Wave 1 — ScratchpadStore")
@MainActor
struct ScratchpadStoreTests {
    @Test("CRUD, pin-first sorting, text counts, and 0600 JSON persistence")
    func crudSortingAndPersistence() throws {
        let dir = try makeTempDirectory(prefix: "scratchpad")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("notes.json")

        let store = ScratchpadStore(storageURL: storeURL, saveDebounceSeconds: 0)
        #expect(store.notes.count == 1)

        let first = store.createNote(title: "Alpha", body: "One two   three\nfour")
        #expect(ScratchpadStore.wordCount(first.body) == 4)
        #expect(ScratchpadStore.charCount(first.body) == first.body.count)

        store.togglePin(id: first.id)
        let second = store.createNote(title: "Beta", body: "Newest unpinned")
        store.updateNote(id: second.id, body: "Updated body")
        store.saveNow()

        #expect(store.sortedNotes.first?.id == first.id)
        #expect(try posixPermissions(at: storeURL) == 0o600)

        let reloaded = ScratchpadStore(storageURL: storeURL, saveDebounceSeconds: 0)
        #expect(reloaded.notes.count == 3)
        #expect(reloaded.sortedNotes.first?.title == "Alpha")
        #expect(reloaded.sortedNotes.first?.isPinned == true)

        reloaded.deleteNote(id: first.id)
        reloaded.saveNow()
        #expect(reloaded.notes.count == 2)
    }

    @Test("sanitizedFileName neutralizes traversal and invalid characters")
    func sanitizedFileNameSafety() {
        let traversal = ScratchpadNote(title: "../../etc/passwd:secret*.txt")
        let name = ScratchpadStore.sanitizedFileName(for: traversal)
        #expect(!name.contains("/"))
        #expect(!name.contains("\\"))
        #expect(!name.contains(".."))
        #expect(!name.hasSuffix(".txt.txt"))
        #expect(name.hasSuffix(".txt"))

        let blank = ScratchpadNote(title: "   ", body: "\n  ")
        #expect(ScratchpadStore.sanitizedFileName(for: blank) == "Scratchpad Note.txt")
    }

    @Test("exportNoteToFileURL writes 0600 contained txt and copies to isolated pasteboard")
    func exportAndClipboard() throws {
        let dir = try makeTempDirectory(prefix: "scratchpad-export")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScratchpadStore(storageURL: dir.appendingPathComponent("notes.json"), saveDebounceSeconds: 0)
        let exportDir = dir.appendingPathComponent("exports", isDirectory: true)

        let note = store.createNote(title: "Sprint/Notes", body: "Ship cleanly")
        let exported1 = try #require(store.exportNoteToFileURL(id: note.id, in: exportDir))
        let exported2 = try #require(store.exportNoteToFileURL(id: note.id, in: exportDir))

        let canonicalExportDir = exportDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        #expect(exported1.path.hasPrefix(canonicalExportDir))
        #expect(exported2.path.hasPrefix(canonicalExportDir))
        #expect(exported1 != exported2)
        #expect(exported1.pathExtension == "txt")
        #expect(try posixPermissions(at: exported1) == 0o600)
        #expect(try String(contentsOf: exported1, encoding: .utf8) == "Sprint/Notes\n\nShip cleanly")

        let pasteboardName = NSPasteboard.Name("dp.test.\(UUID().uuidString)")
        let pasteboard = NSPasteboard(name: pasteboardName)
        defer { pasteboard.releaseGlobally() }
        let copied = store.copyToClipboard(id: note.id, pasteboard: pasteboard)
        #expect(copied == true)
        #expect(pasteboard.string(forType: .string) == "Ship cleanly")
    }
}

@Suite("Wave 1 — ShortcutsRunner")
@MainActor
struct ShortcutsRunnerTests {
    @Test("parseShortcutList trims, drops blanks, preserves order, and deduplicates case-sensitively")
    func parseListBehavior() {
        let raw = "  Build App \n\nDeploy\nBuild App\nbuild app\n  \r\nFocus Mode  \n"
        #expect(ShortcutsRunner.parseShortcutList(raw) == ["Build App", "Deploy", "build app", "Focus Mode"])
    }

    @Test("refresh, validation, and argument-array safety with injected executor")
    func refreshRunAndSafety() async {
        let (suiteName, defaults) = makeTestDefaults("shortcuts")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dangerousName = "Test; echo pwn"
        let log = ShortcutCommandLog(
            defaultOutput: ProcessRunner.Output(
                exitCode: 0,
                terminationReason: .exit,
                stdout: Data("Morning Brief\n\(dangerousName)\n".utf8),
                stderr: Data()
            )
        )
        let runner = ShortcutsRunner(defaults: defaults) { args, _ in
            try await log.recordAndReturn(args)
        }

        // Rejects empty and unknown shortcuts before invoking executor.
        #expect(await runner.run("") == false)
        #expect(await runner.run("Unknown") == false)
        #expect(await log.recordedCalls().isEmpty)

        await runner.refresh()
        #expect(runner.availableShortcuts == ["Morning Brief", dangerousName])

        await log.setNextOutput(
            ProcessRunner.Output(exitCode: 0, terminationReason: .exit, stdout: Data(), stderr: Data())
        )
        #expect(await runner.run(dangerousName) == true)

        let calls = await log.recordedCalls()
        #expect(calls == [["list"], ["run", dangerousName]])
    }

    @Test("togglePin and movePinned persist in isolated UserDefaults")
    func pinPersistence() {
        let (suiteName, defaults) = makeTestDefaults("shortcuts-pins")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let log = ShortcutCommandLog()
        let runner = ShortcutsRunner(defaults: defaults) { args, _ in
            try await log.recordAndReturn(args)
        }

        runner.togglePin("One")
        runner.togglePin("Two")
        runner.togglePin("Three")
        #expect(runner.isPinned("Two") == true)
        runner.movePinned(from: 2, to: 0)
        #expect(runner.pinnedShortcuts == ["Three", "One", "Two"])

        let reloaded = ShortcutsRunner(defaults: defaults) { args, _ in
            try await log.recordAndReturn(args)
        }
        #expect(reloaded.pinnedShortcuts == ["Three", "One", "Two"])

        reloaded.togglePin("One")
        #expect(reloaded.isPinned("One") == false)
        #expect(reloaded.pinnedShortcuts == ["Three", "Two"])
    }
}

@Suite("Wave 1 — KeyboardCleaningLock")
@MainActor
struct KeyboardCleaningLockTests {
    @Test("Clamps duration and matches emergency unlock chord accurately")
    func clampingAndEmergencyChord() {
        #expect(KeyboardCleaningLock.clampedDuration(1) == 15)
        #expect(KeyboardCleaningLock.clampedDuration(60) == 60)
        #expect(KeyboardCleaningLock.clampedDuration(999) == 300)

        let lock = KeyboardCleaningLock(trustCheck: { false }, installTap: false)
        lock.defaultDuration = 5
        #expect(lock.defaultDuration == 15)
        lock.defaultDuration = 500
        #expect(lock.defaultDuration == 300)

        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: .maskCommand) == true)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: [.maskCommand, .maskShift]) == true)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: .maskAlternate) == false)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: []) == false)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 49, flags: .maskCommand) == false)
    }

    @Test("Fails closed when Accessibility permission is denied")
    func deniedTrustFailsClosed() {
        let lock = KeyboardCleaningLock(trustCheck: { false }, installTap: false)
        let started = lock.start(duration: 45)
        #expect(started == false)
        #expect(lock.permissionDenied == true)
        #expect(lock.isLocked == false)
        #expect(lock.remainingSeconds == 0)
    }

    @Test("Starts countdown without real tap and unlocks idempotently")
    func startAndIdempotentUnlock() {
        let lock = KeyboardCleaningLock(trustCheck: { true }, installTap: false)
        let started = lock.start(duration: 400)
        #expect(started == true)
        #expect(lock.permissionDenied == false)
        #expect(lock.isLocked == true)
        #expect(lock.totalDuration == 300)
        #expect(lock.remainingSeconds == 300)

        lock.unlock()
        #expect(lock.isLocked == false)
        #expect(lock.remainingSeconds == 0)

        lock.unlock() // idempotent second call
        #expect(lock.isLocked == false)
        #expect(lock.remainingSeconds == 0)
    }
}
