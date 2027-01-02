import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

private func makeWave6Defaults(_ prefix: String) -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.dev.NotchIsland.tests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (suiteName, defaults)
}

@Suite("Wave 6A — Sleep Recovery")
@MainActor
struct SleepRecoveryTests {
    @Test("KeystrokeHUDController preserves isEnabled across pauseForSleep and resumeAfterWake")
    func keystrokeSleepRecovery() {
        let (suiteName, defaults) = makeWave6Defaults("w6-keystroke")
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

    @Test("WindowDragSnapMonitor preserves isEnabled across pauseForSleep/resumeAfterWake and accepts capsuleRectProvider")
    func dragSnapSleepRecovery() {
        let (suiteName, defaults) = makeWave6Defaults("w6-dragsnap")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let monitor = WindowDragSnapMonitor(defaults: defaults, trustCheck: { true }, installMonitors: false)
        monitor.capsuleRectProvider = { CGRect(x: 620, y: 868, width: 200, height: 32) }
        #expect(monitor.capsuleRectProvider?() != nil)

        monitor.setEnabled(true)
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let strip = CGRect(x: 500, y: 800, width: 440, height: 54)
        monitor.simulateDragPoint(CGPoint(x: 720, y: 895), screenFrame: screen, overlayRect: strip)
        #expect(monitor.isDraggingNearNotch == true)

        monitor.pauseForSleep()
        #expect(monitor.isEnabled == true)
        #expect(monitor.isDraggingNearNotch == false)
        #expect(monitor.hoveredZone == nil)

        monitor.resumeAfterWake()
        #expect(monitor.isEnabled == true)
        #expect(monitor.permissionDenied == false)
    }
}

@Suite("Wave 6B — LiveMeetingStudioController")
@MainActor
struct LiveMeetingStudioTests {
    @Test("Recognizes known meeting apps and formats elapsed durations safely")
    func recognitionAndFormatting() {
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "us.zoom.xos")?.displayName == "Zoom")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "COM.APPLE.FACETIME")?.displayName == "FaceTime")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.microsoft.teams2")?.displayName == "Microsoft Teams")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.cisco.webexmeetingsapp")?.displayName == "Webex")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.tinyspeck.slackmacgap")?.displayName == "Slack Huddle")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.hnc.Discord")?.displayName == "Discord")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.google.Chrome")?.displayName == "Browser Call")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.apple.Safari")?.displayName == "Browser Call")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.example.unknown") == nil)

        #expect(LiveMeetingStudioController.formatElapsed(0) == "0:00")
        #expect(LiveMeetingStudioController.formatElapsed(12 * 60 + 44) == "12:44")
        #expect(LiveMeetingStudioController.formatElapsed(3600 + 5 * 60 + 12) == "1:05:12")
        #expect(LiveMeetingStudioController.formatElapsed(-10) == "0:00")
        #expect(LiveMeetingStudioController.formatElapsed(.nan) == "0:00")
        #expect(LiveMeetingStudioController.formatElapsed(.infinity) == "0:00")
    }

    @Test("ingestSensorState preserves callStartedAt across mute/unmute and clears when idle")
    func sensorTransitions() {
        var now = Date(timeIntervalSince1970: 1_760_000_000)
        let studio = LiveMeetingStudioController(now: { now })

        studio.ingestSensorState(isMicActive: false, isCameraActive: false, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == false)

        studio.ingestSensorState(isMicActive: true, isCameraActive: true, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == true)
        #expect(studio.activeCallAppName == "Zoom")
        let started = studio.callStartedAt

        now = now.addingTimeInterval(125)
        // Simulate muting mic while camera stays active — timer must not reset.
        studio.ingestSensorState(isMicActive: false, isCameraActive: true, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == true)
        #expect(studio.callStartedAt == started)
        #expect(studio.elapsedLabel() == "2:05")

        // Both sensors off ends call cleanly.
        studio.ingestSensorState(isMicActive: false, isCameraActive: false, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == false)
        #expect(studio.callStartedAt == nil)
        #expect(studio.activeCallAppName == nil)
    }
}

@Suite("Wave 6B — ClipboardTransforms")
@MainActor
struct ClipboardTransformsTests {
    @Test("Applies all 10 deterministic transforms accurately")
    func allTransforms() throws {
        let pretty = try #require(ClipboardTransforms.apply(.prettyJSON, to: #"{"b":2,"a":1}"#))
        #expect(pretty.contains("\n"))
        #expect(pretty.range(of: "\"a\"")!.lowerBound < pretty.range(of: "\"b\"")!.lowerBound)

        let minified = try #require(ClipboardTransforms.apply(.minifyJSON, to: "{\n  \"b\": 2,\n  \"a\": 1\n}"))
        #expect(minified == #"{"a":1,"b":2}"#)

        let encoded = try #require(ClipboardTransforms.apply(.base64Encode, to: "Dynamic Pill"))
        #expect(encoded == "RHluYW1pYyBQaWxs")
        #expect(ClipboardTransforms.apply(.base64Decode, to: "  \(encoded)\n") == "Dynamic Pill")

        let urlEncoded = try #require(ClipboardTransforms.apply(.urlEncode, to: "a b&c=1"))
        #expect(urlEncoded.contains("%20") && urlEncoded.contains("%26") && urlEncoded.contains("%3D"))
        #expect(ClipboardTransforms.apply(.urlDecode, to: urlEncoded) == "a b&c=1")

        #expect(ClipboardTransforms.apply(.uppercase, to: "hello") == "HELLO")
        #expect(ClipboardTransforms.apply(.lowercase, to: "HELLO") == "hello")
        #expect(ClipboardTransforms.apply(.titleCase, to: "hello dynamic pill") == "Hello Dynamic Pill")
        #expect(ClipboardTransforms.apply(.trimWhitespace, to: "  hi   there \n") == "hi   there")
    }

    @Test("Invalid JSON or Base64 returns nil and leaves existing pasteboard untouched")
    func invalidInputPreservesPasteboard() {
        #expect(ClipboardTransforms.apply(.prettyJSON, to: "{bad json") == nil)
        #expect(ClipboardTransforms.apply(.minifyJSON, to: "not-json") == nil)
        #expect(ClipboardTransforms.apply(.base64Decode, to: "%%%not-base64%%%") == nil)

        let pb = NSPasteboard(name: NSPasteboard.Name("dp.test.transform.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.setString("KEEP_ME", forType: .string)

        #expect(ClipboardTransforms.applyAndCopy(.prettyJSON, to: "{invalid", pasteboard: pb) == nil)
        #expect(pb.string(forType: .string) == "KEEP_ME")

        let result = ClipboardTransforms.applyAndCopy(.uppercase, to: "ok", pasteboard: pb)
        #expect(result == "OK")
        #expect(pb.string(forType: .string) == "OK")
    }
}

@Suite("Wave 6B — MenuBarSeparator Auto-Rehide")
@MainActor
struct MenuBarAutoRehideTests {
    @Test("Clamps seconds, persists, schedules pending task on reveal, and cancels on hide/disable/stop")
    func autoRehideLifecycle() {
        let (suiteName, defaults) = makeWave6Defaults("w6-rehide")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(MenuBarSeparatorController.clampedAutoRehideSeconds(-5) == 0)
        #expect(MenuBarSeparatorController.clampedAutoRehideSeconds(15) == 15)
        #expect(MenuBarSeparatorController.clampedAutoRehideSeconds(999) == 300)

        let controller = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        controller.setEnabled(true)
        controller.setHidden(false)
        controller.setAutoRehideSeconds(10)
        #expect(controller.autoRehideSeconds == 10)
        #expect(controller.isAutoRehidePending == true)

        controller.setHidden(true)
        #expect(controller.isAutoRehidePending == false)

        controller.toggleHidden()
        #expect(controller.iconsHidden == false)
        #expect(controller.isAutoRehidePending == true)

        controller.stop()
        #expect(controller.isAutoRehidePending == false)

        let reloaded = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        #expect(reloaded.autoRehideSeconds == 10)
        reloaded.setEnabled(false)
        #expect(reloaded.isAutoRehidePending == false)
    }
}

@Suite("Wave 6A — Localization Expansion")
struct LocalizationWave6ATests {
    @Test("Localizable.xcstrings includes File Tray and Clock across all 12 Tier-1 locales (>= 42 keys)")
    func expandedCatalogValidity() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/NotchIsland/Resources/Localizable.xcstrings")

        let data = try Data(contentsOf: url)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])
        #expect(strings.count >= 42)
        #expect(strings["File Tray"] != nil)
        #expect(strings["Clock"] != nil)

        let expectedLocales: Set<String> = [
            "ar", "de", "en", "es", "fr", "hi", "it", "ja", "ko", "pt-BR", "ru", "zh-Hans"
        ]
        for (key, rawEntry) in strings {
            let entry = try #require(rawEntry as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            for locale in expectedLocales {
                let loc = try #require(localizations[locale] as? [String: Any], "Missing \(locale) for \(key)")
                let unit = try #require(loc["stringUnit"] as? [String: Any])
                #expect(unit["state"] as? String == "translated")
                let value = try #require(unit["value"] as? String)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
