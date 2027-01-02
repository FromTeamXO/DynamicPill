import AppKit
import Foundation
import Testing
@testable import NotchIsland

private final class MutableBoolFlag {
    var value: Bool

    init(_ value: Bool) {
        self.value = value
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
        let (suiteName, defaults) = makeTestDefaults("keystroke-denied")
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

@Suite("Wave 6A — KeystrokeHUD Sleep Recovery")
@MainActor
struct KeystrokeHUDSleepRecoveryTests {
    @Test("KeystrokeHUDController preserves isEnabled across pauseForSleep and resumeAfterWake")
    func keystrokeSleepRecovery() {
        let (suiteName, defaults) = makeTestDefaults("w6-keystroke")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = KeystrokeHUDController(
            defaults: defaults,
            secureInputCheck: { false },
            trustCheck: { true },
            installMonitors: false
        )
        controller.setEnabled(true)
        controller.recordKey(keyCode: 36, charactersIgnoringModifiers: "\r", modifiers: [])
        #expect(controller.isEnabled == true)
        #expect(controller.recentKeys.count == 1)

        controller.pauseForSleep()
        #expect(controller.isEnabled == true)
        #expect(controller.recentKeys.isEmpty)

        controller.resumeAfterWake()
        #expect(controller.isEnabled == true)
        #expect(controller.permissionDenied == false)
    }
}
