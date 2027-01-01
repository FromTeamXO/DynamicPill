import AppKit
import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

private func makeWave3TempDirectory(prefix: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeWave3Defaults(_ prefix: String) -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.dev.NotchIsland.tests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (suiteName, defaults)
}

private final class MutableBoolFlag {
    var value: Bool

    init(_ value: Bool) {
        self.value = value
    }
}

@Suite("Wave 3 — RemindersController")
@MainActor
struct RemindersControllerTests {
    @Test("sanitizedTitle trims, rejects blank input, and clamps to 200 characters")
    func sanitizedTitleBehavior() {
        #expect(RemindersController.sanitizedTitle("   \n\t  ") == nil)
        #expect(RemindersController.sanitizedTitle("  Buy milk  ") == "Buy milk")
        let longTitle = String(repeating: "R", count: 250)
        #expect(RemindersController.sanitizedTitle(longTitle)?.count == RemindersController.maxTitleChars)
    }

    @Test("sortReminders orders incomplete first, earliest due first, and undated last")
    func sortOrder() {
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        let undated = ReminderItem(id: "u", title: "Zeta", dueDate: nil, isCompleted: false)
        let later = ReminderItem(id: "l", title: "Later", dueDate: base.addingTimeInterval(3600), isCompleted: false)
        let earlier = ReminderItem(id: "e", title: "Earlier", dueDate: base, isCompleted: false)
        let completed = ReminderItem(id: "c", title: "Done", dueDate: base.addingTimeInterval(-3600), isCompleted: true)

        let sorted = RemindersController.sortReminders([completed, undated, later, earlier])
        #expect(sorted.map(\.id) == ["e", "l", "u", "c"])
    }

    @Test("dueLabel formats overdue, today, tomorrow, and short future dates")
    func dueLabels() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12))!

        let overdue = ReminderItem(id: "1", title: "Old", dueDate: calendar.date(byAdding: .day, value: -1, to: now))
        let today = ReminderItem(id: "2", title: "Now", dueDate: calendar.startOfDay(for: now))
        let tomorrow = ReminderItem(id: "3", title: "Next", dueDate: calendar.date(byAdding: .day, value: 1, to: now))
        let future = ReminderItem(id: "4", title: "Later", dueDate: calendar.date(from: DateComponents(year: 2027, month: 1, day: 20)))
        let undated = ReminderItem(id: "5", title: "None", dueDate: nil)

        #expect(overdue.dueLabel(now: now, calendar: calendar) == "Overdue")
        #expect(today.dueLabel(now: now, calendar: calendar) == "Today")
        #expect(tomorrow.dueLabel(now: now, calendar: calendar) == "Tomorrow")
        #expect(future.dueLabel(now: now, calendar: calendar) == "Jan 20")
        #expect(undated.dueLabel(now: now, calendar: calendar) == nil)
    }

    @Test("Defaults disabled without touching EventKit when autoReadSystemStatus is false")
    func defaultsDisabled() {
        let (suiteName, defaults) = makeWave3Defaults("reminders")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = RemindersController(defaults: defaults, autoReadSystemStatus: false)
        #expect(controller.isEnabled == false)
        #expect(controller.accessState == .notDetermined)
        #expect(controller.reminders.isEmpty)

        controller.setEnabled(true)
        #expect(controller.isEnabled == true)
        #expect(defaults.bool(forKey: RemindersController.enabledDefaultsKey) == true)

        controller.setEnabled(false)
        #expect(controller.isEnabled == false)
        #expect(controller.reminders.isEmpty)
    }
}

@Suite("Wave 3 — KeystrokeHUDController")
@MainActor
struct KeystrokeHUDControllerTests {
    @Test("formatKey renders chords, special keys, and respects showPlainCharacters")
    func formatKeyBehavior() {
        #expect(KeystrokeHUDController.formatKey(keyCode: 40, charactersIgnoringModifiers: "k", modifiers: [.control, .option]) == "⌃⌥K")
        #expect(KeystrokeHUDController.formatKey(keyCode: 35, charactersIgnoringModifiers: "p", modifiers: [.command, .shift]) == "⇧⌘P")
        #expect(KeystrokeHUDController.formatKey(keyCode: 36, charactersIgnoringModifiers: "\r", modifiers: []) == "↩")
        #expect(KeystrokeHUDController.formatKey(keyCode: 53, charactersIgnoringModifiers: "\u{1B}", modifiers: []) == "⎋")
        #expect(KeystrokeHUDController.formatKey(keyCode: 51, charactersIgnoringModifiers: "\u{7F}", modifiers: []) == "⌫")
        #expect(KeystrokeHUDController.formatKey(keyCode: 49, charactersIgnoringModifiers: " ", modifiers: []) == "␣")
        #expect(KeystrokeHUDController.formatKey(keyCode: 126, charactersIgnoringModifiers: nil, modifiers: []) == "↑")

        #expect(KeystrokeHUDController.formatKey(keyCode: 0, charactersIgnoringModifiers: "a", modifiers: [], showPlainCharacters: false) == nil)
        #expect(KeystrokeHUDController.formatKey(keyCode: 0, charactersIgnoringModifiers: "a", modifiers: [], showPlainCharacters: true) == "A")
    }

    @Test("Denied trust check fails closed and secure input drops keystrokes cleanly")
    func trustAndSecureInputSafety() {
        let (suiteName, defaults) = makeWave3Defaults("keystroke-denied")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let denied = KeystrokeHUDController(
            defaults: defaults,
            secureInputCheck: { false },
            trustCheck: { false },
            installMonitors: false
        )
        denied.setEnabled(true)
        #expect(denied.permissionDenied == true)
        #expect(denied.isEnabled == false)
        #expect(denied.recentKeys.isEmpty)

        let secureFlag = MutableBoolFlag(false)
        let allowed = KeystrokeHUDController(
            defaults: defaults,
            secureInputCheck: { secureFlag.value },
            trustCheck: { true },
            installMonitors: false
        )
        allowed.setEnabled(true)
        #expect(allowed.isEnabled == true)

        for i in 0..<7 {
            allowed.recordKey(keyCode: UInt16(i == 0 ? 36 : 49), charactersIgnoringModifiers: " ", modifiers: [])
        }
        #expect(allowed.recentKeys.count == KeystrokeHUDController.maxVisibleKeys)

        secureFlag.value = true
        allowed.recordKey(keyCode: 40, charactersIgnoringModifiers: "k", modifiers: [.command])
        #expect(allowed.isSecureInputActive == true)
        #expect(allowed.recentKeys.isEmpty)

        allowed.stop()
        #expect(allowed.isEnabled == false)
        #expect(allowed.isSecureInputActive == false)
        #expect(allowed.recentKeys.isEmpty)
    }
}

@Suite("Wave 3 — NotchTerminalController")
@MainActor
struct NotchTerminalControllerTests {
    @Test("stripANSI removes CSI and OSC escapes and normalizes line endings")
    func stripANSIEscapes() {
        let raw = "\u{1B}]0;Terminal Title\u{07}\u{1B}[32mOK\u{1B}[0m\r\nLine2\rLine3"
        #expect(NotchTerminalController.stripANSI(raw) == "OK\nLine2\nLine3")
    }

    @Test("appendBounded enforces UTF-8-safe byte cap and line cap")
    func appendBoundedLimits() {
        let lines = NotchTerminalController.appendBounded("a\nb\nc\nd", chunk: "\ne", maxBytes: 1024, maxLines: 3)
        #expect(lines == "c\nd\ne")

        let emojis = String(repeating: "🚀", count: 40) // 160 UTF-8 bytes
        let bounded = NotchTerminalController.appendBounded("", chunk: emojis, maxBytes: 10, maxLines: 10)
        #expect(bounded.utf8.count <= 10)
        #expect(bounded.utf8.count % 4 == 0)
        #expect(!bounded.contains("\u{FFFD}"))
    }

    @Test("resolvedShellPath validates allowlisted executables and init does not spawn")
    func shellResolutionAndIdleInit() {
        #expect(NotchTerminalController.resolvedShellPath("/bin/zsh") == "/bin/zsh")
        #expect(NotchTerminalController.resolvedShellPath("/tmp/not-a-valid-shell") == "/bin/zsh")
        #expect(NotchTerminalController.resolvedShellPath(nil) == "/bin/zsh")

        let terminal = NotchTerminalController(shell: "/tmp/invalid-shell")
        #expect(terminal.isRunning == false)
        #expect(terminal.currentShell == "/bin/zsh")
        #expect(terminal.outputText.isEmpty)
    }
}

@Suite("Wave 3 — CameraGuardController")
@MainActor
struct CameraGuardControllerTests {
    @Test("Disabled by default, ignores events, and edge-detects transitions capped at 25")
    func edgeDetectionAndCap() {
        let (suiteName, defaults) = makeWave3Defaults("camera-guard")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var tick = Date(timeIntervalSince1970: 1_760_000_000)
        let guardController = CameraGuardController(defaults: defaults, now: { tick })
        var callbacks: [Bool] = []
        guardController.onCameraStateChange = { callbacks.append($0) }

        #expect(guardController.isEnabled == false)
        guardController.ingestCameraState(isActive: true)
        #expect(guardController.events.isEmpty)
        #expect(callbacks.isEmpty)

        guardController.setEnabled(true)
        guardController.ingestCameraState(isActive: true)
        guardController.ingestCameraState(isActive: true) // duplicate ignored
        #expect(guardController.events.count == 1)
        #expect(guardController.isCameraInUse == true)
        #expect(callbacks == [true])

        for i in 1...30 {
            tick = tick.addingTimeInterval(Double(i))
            guardController.ingestCameraState(isActive: i % 2 == 0)
        }
        #expect(guardController.events.count == CameraGuardController.maxEvents)
        #expect(guardController.events.first?.timestamp == tick)

        guardController.setEnabled(false)
        #expect(guardController.isCameraInUse == false)
        #expect(guardController.lastAlertAt == nil)

        guardController.clearLog()
        #expect(guardController.events.isEmpty)
    }
}

@Suite("Wave 3 — IdleNotchAnimation")
@MainActor
struct IdleNotchAnimationTests {
    @Test("Parses native JSON with clamping and Lottie JSON safely to lottieFallback")
    func parserValidation() {
        let nativeJSON = Data(#"{"name":"  Aurora Wave  ","style":"wave","colorHex":"38bdf8","periodSeconds":99,"dotCount":20}"#.utf8)
        let native = IdleNotchAnimationParser.parse(data: nativeJSON)
        #expect(native?.name == "Aurora Wave")
        #expect(native?.style == .wave)
        #expect(native?.colorHex == "#38BDF8")
        #expect(native?.periodSeconds == IdleNotchAnimationParser.periodRange.upperBound)
        #expect(native?.dotCount == IdleNotchAnimationParser.dotCountRange.upperBound)

        let lottieJSON = Data(#"{"v":"5.7.4","nm":"Spinner","fr":30,"ip":0,"op":60,"layers":[{},{},{}]}"#.utf8)
        let lottie = IdleNotchAnimationParser.parse(data: lottieJSON)
        #expect(lottie?.name == "Spinner")
        #expect(lottie?.style == .lottieFallback)
        #expect(lottie?.periodSeconds == 2.0)
        #expect(lottie?.dotCount == 3)

        let oversized = Data(repeating: 0x20, count: IdleNotchAnimationParser.maxFileBytes + 1)
        #expect(IdleNotchAnimationParser.parse(data: oversized) == nil)
        #expect(IdleNotchAnimationParser.parse(data: Data("[1,2,3]".utf8)) == nil)
        #expect(IdleNotchAnimationParser.parse(data: Data("{broken".utf8)) == nil)

        #expect(IdleNotchAnimationParser.color(fromHex: "invalid") == PremiumPalette.pearl)
        #expect(IdleNotchAnimationParser.color(fromHex: "#E6EBF5") == IdleNotchAnimationParser.color(fromHex: "e6ebf5"))
    }

    @Test("Store persists imported JSON, rejects symlinks, and resets cleanly")
    func storeImportSymlinkAndReset() throws {
        let dir = try makeWave3TempDirectory(prefix: "idle-anim")
        defer { try? FileManager.default.removeItem(at: dir) }
        let (suiteName, defaults) = makeWave3Defaults("idle-anim")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = IdleNotchAnimationStore(defaults: defaults)
        #expect(store.spec == .defaultSpec)

        let json = Data(##"{"name":"Orbit","style":"orbit","colorHex":"#89B4FA","periodSeconds":2.4,"dotCount":4}"##.utf8)
        #expect(store.importJSON(data: json, fileName: "orbit.json") == true)
        #expect(store.spec.style == .orbit)
        #expect(store.lastError == nil)

        let reloaded = IdleNotchAnimationStore(defaults: defaults)
        #expect(reloaded.spec.name == "Orbit")
        #expect(reloaded.spec.style == .orbit)

        // Symlinks must be rejected via O_NOFOLLOW.
        let targetFile = dir.appendingPathComponent("real.json")
        try json.write(to: targetFile)
        let symlink = dir.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: targetFile)
        #expect(reloaded.importFile(url: symlink) == false)
        #expect(reloaded.lastError != nil)

        reloaded.reset()
        #expect(reloaded.spec == .defaultSpec)
    }
}
