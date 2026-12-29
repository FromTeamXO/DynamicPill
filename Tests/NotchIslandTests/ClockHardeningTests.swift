import AppKit
import Foundation
import SQLite3
import Testing
@testable import NotchIsland

@MainActor
struct ClockHardeningTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClockHardeningTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeStopwatchPlist(
        to url: URL,
        state: Int,
        offset: Double,
        startDate: Date = Date(timeIntervalSinceReferenceDate: 1000),
        paddingBytes: Int = 0
    ) throws {
        var root: [String: Any] = [
            "MTStopwatches": [
                "MTStopwatches": [
                    [
                        "$MTStopwatch": [
                            "MTStopwatchState": state,
                            "MTStopwatchOffset": offset,
                            "MTStopwatchStartDate": startDate
                        ]
                    ]
                ]
            ]
        ]
        if paddingBytes > 0 {
            root["Padding"] = Data(count: paddingBytes)
        }
        let data = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        try data.write(to: url)
    }

    private func makeWALTimerDB(in home: URL, initialDuration: Double?) throws -> (url: URL, db: OpaquePointer) {
        let folder = home.appendingPathComponent("Library/Group Containers/group.com.apple.mobiletimerd", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let dbURL = folder.appendingPathComponent("local.sqlite")
        var db: OpaquePointer?
        #expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK)
        guard let handle = db else {
            throw ClockReading.ReadError.unavailable
        }
        #expect(sqlite3_exec(handle, "PRAGMA journal_mode=WAL", nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_exec(handle, "CREATE TABLE ZMTCDTIMER (ZSTATE INTEGER, ZFIRETIME BLOB, ZLASTMODIFIEDDATE REAL, ZDURATION REAL, ZDISMISSEDDATE REAL)", nil, nil, nil) == SQLITE_OK)
        if let initialDuration {
            let nowRef = Date().timeIntervalSinceReferenceDate
            #expect(sqlite3_exec(handle, "INSERT INTO ZMTCDTIMER VALUES (3,NULL,\(nowRef),\(initialDuration),NULL)", nil, nil, nil) == SQLITE_OK)
        }
        return (dbURL, handle)
    }

    @Test func stopwatchReadingAcceptsValidPlistAndRejectsOversizedOrNonFinite() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = Date(timeIntervalSinceReferenceDate: 1050)
        let validURL = dir.appendingPathComponent("valid.plist")
        try writeStopwatchPlist(to: validURL, state: 1, offset: 42.5, startDate: Date(timeIntervalSinceReferenceDate: 1000))
        #expect(ClockReading.stopwatchReading(url: validURL, now: now) == ClockReading(seconds: 42, paused: true, stopwatch: true))

        try writeStopwatchPlist(to: validURL, state: 2, offset: 10.0, startDate: Date(timeIntervalSinceReferenceDate: 1000))
        #expect(ClockReading.stopwatchReading(url: validURL, now: now) == ClockReading(seconds: 60, paused: false, stopwatch: true))

        let oversizedURL = dir.appendingPathComponent("oversized.plist")
        try writeStopwatchPlist(
            to: oversizedURL,
            state: 1,
            offset: 42.5,
            paddingBytes: ClockReading.maxStopwatchPlistBytes + 1024
        )
        #expect(ClockReading.stopwatchReading(url: oversizedURL, now: now) == nil)

        for nonFinite in [Double.nan, .infinity, -.infinity] {
            let badURL = dir.appendingPathComponent("nonfinite-\(UUID().uuidString).plist")
            try writeStopwatchPlist(to: badURL, state: 1, offset: nonFinite)
            #expect(ClockReading.stopwatchReading(url: badURL, now: now) == nil)
            try writeStopwatchPlist(to: badURL, state: 2, offset: nonFinite)
            #expect(ClockReading.stopwatchReading(url: badURL, now: now) == nil)
        }

        // Non-regular file (directory) must be rejected cleanly.
        #expect(ClockReading.stopwatchReading(url: dir, now: now) == nil)
    }

    @Test func snapshotReadsWALDatabaseCleanlyAndHandlesMissingFile() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (dbURL, db) = try makeWALTimerDB(in: dir, initialDuration: nil)
        defer { sqlite3_close(db) }

        let now = Date(timeIntervalSinceReferenceDate: 2000)
        #expect(sqlite3_exec(db, "INSERT INTO ZMTCDTIMER VALUES (3,NULL,2000,300,NULL)", nil, nil, nil) == SQLITE_OK)
        let reading = try ClockReading.snapshot(path: dbURL.path, now: now.addingTimeInterval(5))
        #expect(reading == ClockReading(seconds: 295, paused: false, duration: 300))

        // Open writer transaction stays uncommitted while WAL snapshot still reads committed row.
        #expect(sqlite3_exec(db, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_exec(db, "DELETE FROM ZMTCDTIMER", nil, nil, nil) == SQLITE_OK)
        let duringWrite = try ClockReading.snapshot(path: dbURL.path, now: now.addingTimeInterval(5))
        #expect(duringWrite == ClockReading(seconds: 295, paused: false, duration: 300))
        #expect(sqlite3_exec(db, "ROLLBACK", nil, nil, nil) == SQLITE_OK)

        let missingPath = dir.appendingPathComponent("missing.sqlite").path
        #expect(throws: ClockReading.ReadError.self) {
            _ = try ClockReading.snapshot(path: missingPath, now: now)
        }
    }

    @Test func suspendedClockIgnoresWatcherUpdatesUntilWakeOrManualRefresh() async throws {
        let home = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: home) }

        let (_, db) = try makeWALTimerDB(in: home, initialDuration: 300)
        defer { sqlite3_close(db) }

        let workspaceCenter = NotificationCenter()
        let distributedCenter = NotificationCenter()
        let clock = ClockActivity(
            home: home,
            workspaceCenter: workspaceCenter,
            distributedCenter: distributedCenter
        )

        for _ in 0..<80 where clock.current == nil {
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(clock.current?.duration == 300)

        workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        let nowRef = Date().timeIntervalSinceReferenceDate
        #expect(sqlite3_exec(db, "DELETE FROM ZMTCDTIMER; INSERT INTO ZMTCDTIMER VALUES (3,NULL,\(nowRef),600,NULL)", nil, nil, nil) == SQLITE_OK)

        try await Task.sleep(for: .milliseconds(350))
        #expect(clock.current?.duration == 300)

        workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        for _ in 0..<80 where clock.current?.duration != 600 {
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(clock.current?.duration == 600)

        // While suspended, manual refresh() still executes as before.
        workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(sqlite3_exec(db, "DELETE FROM ZMTCDTIMER", nil, nil, nil) == SQLITE_OK)
        try await Task.sleep(for: .milliseconds(350))
        #expect(clock.current?.duration == 600)

        clock.refresh()
        for _ in 0..<80 where clock.current != nil {
            try await Task.sleep(for: .milliseconds(15))
        }
        #expect(clock.current == nil)
    }

    @Test func localizedLabelsPreferLocalizedStringsAndKeepEnglishFallback() {
        let systemLabels = ClockLocalizedLabels.load()
        #expect(systemLabels.timerTabs.contains("Timers"))
        #expect(systemLabels.timerTabs.contains("Timer"))
        #expect(systemLabels.pauseTokens.contains("pause"))
        #expect(systemLabels.resumeTokens.contains("resume"))

        let fallbackLabels = ClockLocalizedLabels.load(bundle: nil)
        #expect(fallbackLabels.timerTabs == ["Timers", "Timer"])
        #expect(fallbackLabels.pauseTokens == ["pause"])
        #expect(fallbackLabels.resumeTokens == ["resume"])

        let frenchLabels = ClockLocalizedLabels.fromResolvedStrings(
            timersTab: "Minuteurs",
            timerTab: "Minuteur",
            pauseLabel: "Pause",
            resumeLabel: "Reprendre"
        )
        #expect(frenchLabels.timerTabs == ["Minuteurs", "Minuteur", "Timers", "Timer"])
        #expect(frenchLabels.pauseTokens.contains("pause"))
        #expect(frenchLabels.resumeTokens.contains("reprendre"))
        #expect(frenchLabels.resumeTokens.contains("resume"))
        #expect(frenchLabels.isAlreadySatisfied(command: .pause, labelText: "Reprendre"))
        #expect(!frenchLabels.isAlreadySatisfied(command: .resume, labelText: "Reprendre"))
        #expect(frenchLabels.isAlreadySatisfied(command: .resume, labelText: "Pause"))
        #expect(!frenchLabels.isAlreadySatisfied(command: .pause, labelText: "Pause"))

        let sharedWordLabels = ClockLocalizedLabels.fromResolvedStrings(
            timersTab: "Timers",
            timerTab: "Timer",
            pauseLabel: "Pause Timer",
            resumeLabel: "Resume Timer"
        )
        #expect(!sharedWordLabels.pauseTokens.contains("timer"))
        #expect(!sharedWordLabels.resumeTokens.contains("timer"))
        #expect(!sharedWordLabels.isAlreadySatisfied(command: .pause, labelText: "Timer"))
    }
}
