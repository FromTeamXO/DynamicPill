import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

private actor CaptureCallLog {
    private(set) var calls: [[String]] = []
    private var behavior: @Sendable ([String]) throws -> ProcessRunner.Output

    init(behavior: @escaping @Sendable ([String]) throws -> ProcessRunner.Output) {
        self.behavior = behavior
    }

    func setBehavior(_ next: @escaping @Sendable ([String]) throws -> ProcessRunner.Output) {
        behavior = next
    }

    func invoke(_ args: [String]) throws -> ProcessRunner.Output {
        calls.append(args)
        return try behavior(args)
    }

    func recordedCalls() -> [[String]] {
        calls
    }
}

private func makeWave4TempDirectory(prefix: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeWave4Defaults(_ prefix: String) -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.dev.NotchIsland.tests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (suiteName, defaults)
}

@Suite("Wave 4 — MenuBarSeparatorController")
@MainActor
struct MenuBarSeparatorControllerTests {
    @Test("Defaults off, computes separator lengths, and persists enabled/hidden state without status items")
    func defaultsLengthsAndPersistence() {
        let (suiteName, defaults) = makeWave4Defaults("menubar-sep")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(MenuBarSeparatorController.separatorLength(isHidden: true) == 10_000)
        #expect(MenuBarSeparatorController.separatorLength(isHidden: false) == 20)

        let controller = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        #expect(controller.isEnabled == false)
        #expect(controller.iconsHidden == false)

        controller.setEnabled(true)
        controller.toggleHidden()
        #expect(controller.isEnabled == true)
        #expect(controller.iconsHidden == true)

        let reloaded = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        #expect(reloaded.isEnabled == true)
        #expect(reloaded.iconsHidden == true)

        reloaded.setHidden(false)
        #expect(reloaded.iconsHidden == false)
        reloaded.setEnabled(false)
        #expect(reloaded.isEnabled == false)
        reloaded.stop()
        #expect(reloaded.isEnabled == false)
    }
}

@Suite("Wave 4 — SystemPulseController")
@MainActor
struct SystemPulseControllerTests {
    @Test("formatThroughput, deltaBytesPerSec, and appendSample handle edge cases safely")
    func pureHelpers() {
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 0) == "0 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 420) == "420 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 12.4 * 1024) == "12.4 KB/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 3.2 * 1024 * 1024) == "3.2 MB/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 1.5 * 1024 * 1024 * 1024) == "1.50 GB/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: -100) == "0 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: .nan) == "0 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: .infinity) == "0 B/s")

        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 3000, elapsed: 2.0) == 1000.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 5000, current: 1000, elapsed: 1.0) == 0.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 2000, elapsed: 0.0) == 0.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 2000, elapsed: -1.0) == 0.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 2000, elapsed: .nan) == 0.0)

        var ring: [SystemPulseSample] = []
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        for i in 0..<(SystemPulseController.maxSamples + 5) {
            let sample = SystemPulseSample(
                timestamp: base.addingTimeInterval(Double(i)),
                cpuPercent: i,
                memoryPercent: 50,
                rxBytesPerSec: 0,
                txBytesPerSec: 0
            )
            ring = SystemPulseController.appendSample(sample, to: ring)
        }
        #expect(ring.count == SystemPulseController.maxSamples)
        #expect(ring.first?.cpuPercent == 5)
        #expect(ring.last?.cpuPercent == SystemPulseController.maxSamples + 4)
    }
}

@Suite("Wave 4 — ScreenCaptureController")
@MainActor
struct ScreenCaptureControllerTests {
    @Test("Builds safe argument arrays and contained PNG capture URLs")
    func argumentsAndURLs() throws {
        let dir = try makeWave4TempDirectory(prefix: "capture-url")
        defer { try? FileManager.default.removeItem(at: dir) }

        #expect(ScreenCaptureController.arguments(for: .selection, outputPath: "/tmp/out.png") == ["-i", "-x", "/tmp/out.png"])
        #expect(ScreenCaptureController.arguments(for: .window, outputPath: "/tmp/out.png") == ["-W", "-x", "/tmp/out.png"])
        #expect(ScreenCaptureController.arguments(for: .fullScreen, outputPath: "/tmp/out.png") == ["-x", "/tmp/out.png"])

        let date = Date(timeIntervalSince1970: 1_760_000_000)
        let url = ScreenCaptureController.sanitizedCaptureURL(in: dir, timestamp: date)
        let canonicalPrefix = dir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        #expect(url.path.hasPrefix(canonicalPrefix))
        #expect(url.pathExtension == "png")
        #expect(url.lastPathComponent.hasPrefix("Capture-"))
    }

    @Test("Handles success, user cancel, and failure cleanly with injected executor")
    func captureLifecycle() async throws {
        let dir = try makeWave4TempDirectory(prefix: "capture-exec")
        defer { try? FileManager.default.removeItem(at: dir) }

        // Minimal valid 1x1 PNG bytes.
        let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let log = CaptureCallLog { args in
            if let path = args.last {
                try tinyPNG.write(to: URL(fileURLWithPath: path))
            }
            return ProcessRunner.Output(exitCode: 0, terminationReason: .exit, stdout: Data(), stderr: Data())
        }

        let controller = ScreenCaptureController(
            executor: { args, _ in try await log.invoke(args) },
            outputDirectory: dir
        )

        var statuses: [(String, Bool)] = []
        controller.onStatus = { message, isError in
            statuses.append((message, isError))
        }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("dp.test.capture.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        let captured = try #require(await controller.capture(mode: .selection, tray: nil, pasteboard: pasteboard))
        #expect(controller.lastCapturedURL == captured)
        #expect(controller.lastError == nil)
        #expect(statuses.last?.1 == false)
        #expect(FileManager.default.fileExists(atPath: captured.path))

        // Cancel: exit 1 with empty stderr returns nil without recording lastError.
        await log.setBehavior { _ in
            ProcessRunner.Output(exitCode: 1, terminationReason: .exit, stdout: Data(), stderr: Data())
        }
        let cancelled = await controller.capture(mode: .window, tray: nil, pasteboard: nil)
        #expect(cancelled == nil)
        #expect(controller.lastError == nil)

        // Failure: exit 1 with stderr sets lastError and reports error status.
        await log.setBehavior { _ in
            ProcessRunner.Output(
                exitCode: 1,
                terminationReason: .exit,
                stdout: Data(),
                stderr: Data("Permission denied".utf8)
            )
        }
        let failed = await controller.capture(mode: .fullScreen, tray: nil, pasteboard: nil)
        #expect(failed == nil)
        #expect(controller.lastError == "Permission denied")
        #expect(statuses.last?.1 == true)

        let calls = await log.recordedCalls()
        #expect(calls.count == 3)
        #expect(calls[0].prefix(2) == ["-i", "-x"])
        #expect(calls[1].prefix(2) == ["-W", "-x"])
        #expect(calls[2].prefix(1) == ["-x"])
    }
}

@Suite("Wave 4 — FocusQuietHoursController")
@MainActor
struct FocusQuietHoursControllerTests {
    @Test("Clamps schedule and evaluates overnight, same-day, and degenerate windows accurately")
    func scheduleEvaluation() {
        let clamped = QuietHoursSchedule(
            isEnabled: true,
            startHour: 29,
            startMinute: -5,
            endHour: -2,
            endMinute: 99,
            allowCriticalOnly: true
        ).clamped()
        #expect(clamped.startHour == 23)
        #expect(clamped.startMinute == 0)
        #expect(clamped.endHour == 0)
        #expect(clamped.endMinute == 59)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: hour, minute: minute))!
        }

        let overnight = QuietHoursSchedule(isEnabled: true, startHour: 22, startMinute: 0, endHour: 7, endMinute: 0)
        #expect(overnight.isActive(at: at(23, 30), calendar: calendar) == true)
        #expect(overnight.isActive(at: at(6, 59), calendar: calendar) == true)
        #expect(overnight.isActive(at: at(7, 0), calendar: calendar) == false)
        #expect(overnight.isActive(at: at(14, 0), calendar: calendar) == false)

        let sameDay = QuietHoursSchedule(isEnabled: true, startHour: 13, startMinute: 0, endHour: 15, endMinute: 0)
        #expect(sameDay.isActive(at: at(13, 0), calendar: calendar) == true)
        #expect(sameDay.isActive(at: at(14, 45), calendar: calendar) == true)
        #expect(sameDay.isActive(at: at(15, 0), calendar: calendar) == false)

        let degenerate = QuietHoursSchedule(isEnabled: true, startHour: 10, startMinute: 0, endHour: 10, endMinute: 0)
        #expect(degenerate.isActive(at: at(10, 0), calendar: calendar) == false)
    }

    @Test("shouldSuppressAlert honors manual mute, schedule, allowCriticalOnly, and persistence")
    func suppressionAndPersistence() {
        let (suiteName, defaults) = makeWave4Defaults("quiet-hours")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let night = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 23, minute: 0))!
        let day = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12, minute: 0))!

        let controller = FocusQuietHoursController(defaults: defaults, now: { day }, calendar: calendar)
        #expect(controller.shouldSuppressAlert(priority: .normal) == false)

        controller.setManualQuietMode(true)
        #expect(controller.shouldSuppressAlert(priority: .normal, at: day) == true)
        #expect(controller.shouldSuppressAlert(priority: .critical, at: day) == false)

        controller.updateSchedule(QuietHoursSchedule(isEnabled: true, startHour: 22, startMinute: 0, endHour: 7, endMinute: 0, allowCriticalOnly: false))
        #expect(controller.shouldSuppressAlert(priority: .critical, at: day) == true)

        controller.setManualQuietMode(false)
        #expect(controller.shouldSuppressAlert(priority: .normal, at: day) == false)
        #expect(controller.shouldSuppressAlert(priority: .normal, at: night) == true)
        #expect(controller.shouldSuppressAlert(priority: .critical, at: night) == true)

        let reloaded = FocusQuietHoursController(defaults: defaults, now: { night }, calendar: calendar)
        #expect(reloaded.schedule.isEnabled == true)
        #expect(reloaded.schedule.allowCriticalOnly == false)
        #expect(reloaded.manualQuietMode == false)
    }
}

@Suite("Wave 4 — Localization Catalog")
struct LocalizationWave4Tests {
    @Test("Localizable.xcstrings contains >= 40 keys translated across all 12 Tier-1 locales")
    func allTwelveLocalesTranslated() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/NotchIsland/Resources/Localizable.xcstrings")

        let data = try Data(contentsOf: url)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["sourceLanguage"] as? String == "en")
        #expect(root["version"] as? String == "1.0")

        let strings = try #require(root["strings"] as? [String: Any])
        #expect(strings.count >= 40)

        let expectedLocales: Set<String> = [
            "ar", "de", "en", "es", "fr", "hi", "it", "ja", "ko", "pt-BR", "ru", "zh-Hans"
        ]
        for (key, rawEntry) in strings {
            let entry = try #require(rawEntry as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            for locale in expectedLocales {
                let locDict = try #require(localizations[locale] as? [String: Any], "Missing locale \(locale) for key \(key)")
                let unit = try #require(locDict["stringUnit"] as? [String: Any])
                #expect(unit["state"] as? String == "translated")
                let value = try #require(unit["value"] as? String)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
