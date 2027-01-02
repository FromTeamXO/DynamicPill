import AppKit
import CoreAudio
import CoreGraphics
import Foundation
import os
import Testing
@testable import NotchIsland

@Suite("Milestone 2 Native Workspace Features")
@MainActor
struct Milestone2Tests {
    private func makeDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suite = "com.dev.NotchIsland.tests.m2.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    // MARK: - 1. NotchStateMachine & NotchAnimationTokens

    @Test("NotchStateMachine transitions and duplicate-transition return values")
    func notchStateMachineTransitions() {
        var machine = NotchStateMachine()
        #expect(machine.phase == .closed)
        #expect(machine.reason == nil)
        #expect(!machine.isExpanded)
        #expect(!machine.isPeeking)

        // Closing while already closed is a no-op
        let closeWhenClosed = machine.close()
        #expect(closeWhenClosed == false)

        // closed -> peeking
        let peekFromClosed = machine.peek(reason: .hover)
        #expect(peekFromClosed == true)
        #expect(machine.phase == .peeking)
        #expect(machine.reason == .hover)
        #expect(machine.isPeeking)
        #expect(!machine.isExpanded)

        // Duplicate peek does not transition
        let duplicatePeek = machine.peek(reason: .notification)
        #expect(duplicatePeek == false)
        #expect(machine.phase == .peeking)
        #expect(machine.reason == .hover)

        // peeking -> expanded
        let openFromPeek = machine.open(reason: .click)
        #expect(openFromPeek == true)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .click)
        #expect(machine.isExpanded)
        #expect(!machine.isPeeking)

        // Peeking while expanded never demotes
        let peekWhenExpanded = machine.peek(reason: .hover)
        #expect(peekWhenExpanded == false)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .click)

        // Opening while already expanded returns false but updates reason
        let openWhenExpanded = machine.open(reason: .knock)
        #expect(openWhenExpanded == false)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .knock)

        // expanded -> closed
        let closeFromExpanded = machine.close()
        #expect(closeFromExpanded == true)
        #expect(machine.phase == .closed)
        #expect(machine.reason == nil)

        // Direct closed -> expanded
        let openFromClosed = machine.open(reason: .shortcut)
        #expect(openFromClosed == true)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .shortcut)
        let closeAgain = machine.close()
        #expect(closeAgain == true)

        // Init with closed ignores non-nil reason
        let sanitized = NotchStateMachine(phase: .closed, reason: .drag)
        #expect(sanitized.reason == nil)
    }

    @Test("NotchAnimationTokens respects Reduce Motion")
    func notchAnimationTokensReduceMotion() {
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.closedToPeek, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.peekToExpanded, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.collapse, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hoverBounce, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hudTransition, reducedMotion: true) == nil)

        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.closedToPeek, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.peekToExpanded, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.collapse, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hoverBounce, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hudTransition, reducedMotion: false) != nil)
    }

    // MARK: - 2. KnockDetector

    private func send(
        _ detector: inout KnockDetector,
        flags: NSEvent.ModifierFlags,
        isKeyDown: Bool = false,
        timestamp: TimeInterval,
        modifier: KnockModifier,
        maxInterval: TimeInterval = 0.35
    ) -> Bool {
        detector.process(
            flags: flags,
            isKeyDown: isKeyDown,
            timestamp: timestamp,
            modifier: modifier,
            maxInterval: maxInterval
        )
    }

    @Test("KnockDetector detects clean double-tap within maxInterval")
    func knockCleanDoubleTap() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .option)
        let e2 = send(&detector, flags: [], timestamp: 1.08, modifier: .option)
        let e3 = send(&detector, flags: .option, timestamp: 1.18, modifier: .option)
        let e4 = send(&detector, flags: [], timestamp: 1.26, modifier: .option)
        #expect(!e1 && !e2 && !e3 && e4)

        // Consumed sequence must not trigger on a single subsequent tap
        let e5 = send(&detector, flags: .option, timestamp: 1.32, modifier: .option)
        let e6 = send(&detector, flags: [], timestamp: 1.38, modifier: .option)
        #expect(!e5 && !e6)
    }

    @Test("KnockDetector ignores Caps Lock alongside target modifier")
    func knockIgnoresCapsLock() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: [.command, .capsLock], timestamp: 2.00, modifier: .command)
        let e2 = send(&detector, flags: [.capsLock], timestamp: 2.06, modifier: .command)
        let e3 = send(&detector, flags: [.command, .capsLock], timestamp: 2.15, modifier: .command)
        let e4 = send(&detector, flags: [.capsLock], timestamp: 2.22, modifier: .command)
        #expect(!e1 && !e2 && !e3 && e4)
    }

    @Test("KnockDetector rejects too-slow double-tap")
    func knockRejectsSlowInterval() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .option, maxInterval: 0.35)
        let e2 = send(&detector, flags: [], timestamp: 1.05, modifier: .option, maxInterval: 0.35)
        let e3 = send(&detector, flags: .option, timestamp: 1.40, modifier: .option, maxInterval: 0.35)
        let e4 = send(&detector, flags: [], timestamp: 1.50, modifier: .option, maxInterval: 0.35)
        #expect(!e1 && !e2 && !e3 && !e4)
    }

    @Test("KnockDetector rejects held-key repeats")
    func knockRejectsHeldRepeats() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .control, timestamp: 1.00, modifier: .control)
        let e2 = send(&detector, flags: .control, timestamp: 1.05, modifier: .control)
        let e3 = send(&detector, flags: .control, timestamp: 1.10, modifier: .control)
        let e4 = send(&detector, flags: [], timestamp: 1.20, modifier: .control)
        #expect(!e1 && !e2 && !e3 && !e4)
    }

    @Test("KnockDetector rejects extra modifier chords and keyDown chords")
    func knockRejectsChords() {
        var detector = KnockDetector()
        // Extra modifier chord (Option + Shift)
        let a1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .option)
        let a2 = send(&detector, flags: [.option, .shift], timestamp: 1.05, modifier: .option)
        let a3 = send(&detector, flags: .option, timestamp: 1.10, modifier: .option)
        let a4 = send(&detector, flags: [], timestamp: 1.15, modifier: .option)
        // Follow-up single tap must still not trigger
        let a5 = send(&detector, flags: .option, timestamp: 1.20, modifier: .option)
        let a6 = send(&detector, flags: [], timestamp: 1.26, modifier: .option)
        #expect(!a1 && !a2 && !a3 && !a4 && !a5 && !a6)

        // keyDown chord (Option + key)
        detector.reset()
        let b1 = send(&detector, flags: .option, timestamp: 2.00, modifier: .option)
        let b2 = send(&detector, flags: .option, isKeyDown: true, timestamp: 2.05, modifier: .option)
        let b3 = send(&detector, flags: [], timestamp: 2.10, modifier: .option)
        let b4 = send(&detector, flags: .option, timestamp: 2.18, modifier: .option)
        let b5 = send(&detector, flags: [], timestamp: 2.24, modifier: .option)
        #expect(!b1 && !b2 && !b3 && !b4 && !b5)

        // keyDown between first release and second tap clears prior tap
        detector.reset()
        let c1 = send(&detector, flags: .shift, timestamp: 3.00, modifier: .shift)
        let c2 = send(&detector, flags: [], timestamp: 3.05, modifier: .shift)
        let c3 = send(&detector, flags: [], isKeyDown: true, timestamp: 3.12, modifier: .shift)
        let c4 = send(&detector, flags: .shift, timestamp: 3.18, modifier: .shift)
        let c5 = send(&detector, flags: [], timestamp: 3.24, modifier: .shift)
        #expect(!c1 && !c2 && !c3 && !c4 && !c5)
    }

    @Test("KnockDetector rejects .off modifier")
    func knockRejectsOffModifier() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .off)
        let e2 = send(&detector, flags: [], timestamp: 1.05, modifier: .off)
        let e3 = send(&detector, flags: .option, timestamp: 1.12, modifier: .off)
        let e4 = send(&detector, flags: [], timestamp: 1.18, modifier: .off)
        #expect(!e1 && !e2 && !e3 && !e4)
    }

    // MARK: - 3. HideNotchOverlayController.overlayFrame

    @Test("HideNotchOverlayController.overlayFrame handles flat and notched displays")
    func hideNotchOverlayFrames() {
        let flatDisplay = DisplayInfo(
            id: 1,
            name: "Studio Display",
            frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415),
            safeAreaTop: 0,
            auxiliaryLeftWidth: nil,
            auxiliaryRightWidth: nil
        )
        #expect(HideNotchOverlayController.overlayFrame(for: flatDisplay) == nil)

        let notchedPrimary = DisplayInfo(
            id: 2,
            name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxiliaryLeftWidth: 660,
            auxiliaryRightWidth: 660
        )
        #expect(
            HideNotchOverlayController.overlayFrame(for: notchedPrimary)
                == CGRect(x: 0, y: 944, width: 1512, height: 38)
        )

        let notchedSecondary = DisplayInfo(
            id: 3,
            name: "Secondary Notched",
            frame: CGRect(x: -1728, y: 120, width: 1728, height: 1117),
            visibleFrame: CGRect(x: -1728, y: 120, width: 1728, height: 1080),
            safeAreaTop: 37,
            auxiliaryLeftWidth: 760,
            auxiliaryRightWidth: 760
        )
        #expect(
            HideNotchOverlayController.overlayFrame(for: notchedSecondary)
                == CGRect(x: -1728, y: 1200, width: 1728, height: 37)
        )
    }

    // MARK: - 4. WorkspacePreferences M2 Persistence & Clamping

    @Test("WorkspacePreferences persists M2 settings, clamps ranges, and sanitizes detached tabs")
    func workspacePreferencesM2() {
        let suiteName = "prefs.\(UUID().uuidString)"
        let defaults = makeDefaults(suiteName)
        defer { defaults.removePersistentDomain(forName: "com.dev.NotchIsland.tests.m2.\(suiteName)") }

        let prefs = WorkspacePreferences(defaults: defaults)
        #expect(prefs.knockModifier == .option)
        #expect(prefs.panelWidth == WorkspacePreferences.defaultPanelWidth)
        #expect(prefs.panelHeight == WorkspacePreferences.defaultPanelHeight)
        #expect(prefs.hideNotchEnabled == false)
        #expect(prefs.altHUDStyle == .notchCapsule)
        #expect(prefs.capsLockHUDEnabled == true)
        #expect(prefs.fullChargeThreshold == 100)
        #expect(prefs.lowBatterySoundEnabled == false)
        #expect(prefs.lowPeripheralBatteryThreshold == 20)
        #expect(prefs.detachedTabs.isEmpty)

        // Clamping bounds
        prefs.setPanelWidth(100)
        #expect(prefs.panelWidth == 308)
        prefs.setPanelWidth(999)
        #expect(prefs.panelWidth == 680)
        prefs.setPanelWidth(512)

        prefs.setPanelHeight(80)
        #expect(prefs.panelHeight == 180)
        prefs.setPanelHeight(1200)
        #expect(prefs.panelHeight == 720)
        prefs.setPanelHeight(480)

        prefs.setFullChargeThreshold(40)
        #expect(prefs.fullChargeThreshold == 80)
        prefs.setFullChargeThreshold(150)
        #expect(prefs.fullChargeThreshold == 100)
        prefs.setFullChargeThreshold(85)

        prefs.setLowPeripheralBatteryThreshold(1)
        #expect(prefs.lowPeripheralBatteryThreshold == 5)
        prefs.setLowPeripheralBatteryThreshold(90)
        #expect(prefs.lowPeripheralBatteryThreshold == 50)
        prefs.setLowPeripheralBatteryThreshold(15)

        // Other M2 values
        prefs.setKnockModifier(.command)
        prefs.setHideNotchEnabled(true)
        prefs.setAltHUDStyle(.circularGauge)
        prefs.setCapsLockHUDEnabled(false)
        prefs.setLowBatterySoundEnabled(true)

        // Detached tabs: ignores non-tab modules, deduplicates
        prefs.setDetached(true, for: .lyrics)
        prefs.setDetached(true, for: .power)
        prefs.setDetached(true, for: .systemHUD)
        #expect(prefs.detachedTabs.isEmpty)

        prefs.setDetached(true, for: .music)
        prefs.setDetached(true, for: .music)
        prefs.setDetached(true, for: .clock)
        #expect(prefs.detachedTabs == [.music, .clock])
        #expect(prefs.isDetached(.music))

        // Reload from UserDefaults
        let reloaded = WorkspacePreferences(defaults: defaults)
        #expect(reloaded.knockModifier == .command)
        #expect(reloaded.panelWidth == 512)
        #expect(reloaded.panelHeight == 480)
        #expect(reloaded.hideNotchEnabled == true)
        #expect(reloaded.altHUDStyle == .circularGauge)
        #expect(reloaded.capsLockHUDEnabled == false)
        #expect(reloaded.fullChargeThreshold == 85)
        #expect(reloaded.lowBatterySoundEnabled == true)
        #expect(reloaded.lowPeripheralBatteryThreshold == 15)
        #expect(reloaded.detachedTabs == [.music, .clock])

        // Toggle & reset
        reloaded.toggleDetached(.music)
        #expect(reloaded.detachedTabs == [.clock])
        reloaded.resetPanelSize()
        #expect(reloaded.panelWidth == WorkspacePreferences.defaultPanelWidth)
        #expect(reloaded.panelHeight == WorkspacePreferences.defaultPanelHeight)
    }

    // MARK: - 5. KeepAwakeController

    @Test("KeepAwakeController acquire, release, toggle, idempotency, and failure handling")
    func keepAwakeLifecycle() {
        let state = OSAllocatedUnfairLock(initialState: (acquired: 0, released: [UInt32](), shouldFail: false))
        let controller = KeepAwakeController(
            acquireAssertion: {
                state.withLock { s in
                    if s.shouldFail { return nil }
                    s.acquired += 1
                    return UInt32(100 + s.acquired)
                }
            },
            releaseAssertion: { id in
                state.withLock { s in
                    s.released.append(id)
                }
            }
        )

        #expect(!controller.isActive)

        // Enabling twice only acquires once
        controller.setEnabled(true)
        #expect(controller.isActive)
        controller.setEnabled(true)
        #expect(state.withLock { $0.acquired } == 1)

        // Release twice only releases once
        controller.release()
        #expect(!controller.isActive)
        controller.release()
        #expect(state.withLock { $0.released } == [101])

        // Toggle on/off
        controller.toggle()
        #expect(controller.isActive)
        #expect(state.withLock { $0.acquired } == 2)
        controller.toggle()
        #expect(!controller.isActive)
        #expect(state.withLock { $0.released } == [101, 102])

        // Acquire failure leaves inactive
        state.withLock { $0.shouldFail = true }
        controller.setEnabled(true)
        #expect(!controller.isActive)
    }

    // MARK: - 6. AudioOutputSwitcher

    @Test("AudioOutputSwitcher refreshes devices and updates default via injected closures")
    func audioOutputSwitcherInjected() {
        let speakers = AudioOutputDevice(
            id: 10,
            uid: "builtin-speakers",
            name: "MacBook Pro Speakers",
            transportType: kAudioDeviceTransportTypeBuiltIn,
            isDefault: true
        )
        let airPods = AudioOutputDevice(
            id: 20,
            uid: "airpods-pro",
            name: "AirPods Pro",
            transportType: kAudioDeviceTransportTypeBluetooth,
            isDefault: false
        )
        let setCalls = OSAllocatedUnfairLock(initialState: (ids: [AudioDeviceID](), allowSet: true))

        let switcher = AudioOutputSwitcher(
            deviceProvider: { ([speakers, airPods], speakers.id) },
            defaultSetter: { id in
                setCalls.withLock { s in
                    s.ids.append(id)
                    return s.allowSet
                }
            }
        )

        switcher.refresh()
        #expect(switcher.devices.count == 2)
        #expect(switcher.defaultDeviceID == 10)
        #expect(speakers.symbol == "laptopcomputer")
        #expect(airPods.symbol == "airpodspro")

        #expect(switcher.select(airPods) == true)
        #expect(switcher.defaultDeviceID == 20)
        #expect(switcher.devices.first(where: { $0.id == 20 })?.isDefault == true)
        #expect(switcher.devices.first(where: { $0.id == 10 })?.isDefault == false)

        // Failed setter leaves previous default intact
        setCalls.withLock { $0.allowSet = false }
        #expect(switcher.select(speakers) == false)
        #expect(switcher.defaultDeviceID == 20)
        #expect(setCalls.withLock { $0.ids } == [20, 10])
    }

    // MARK: - 7. PeripheralBatteryMonitor

    @Test("PeripheralBatteryMonitor parses Magic devices, filters invalid entries, and dedupes IDs")
    func peripheralBatteryParsing() {
        let entries: [[String: Any]] = [
            ["Product": "Magic Mouse", "BatteryPercent": 42, "SerialNumber": "MM-1"],
            ["Product": "Magic Mouse Duplicate", "BatteryPercent": 40, "SerialNumber": "MM-1"],
            ["Product": "Magic Keyboard", "BatteryPercent": 88, "DeviceAddress": "AA-BB-CC"],
            ["Product": "Magic Trackpad", "BatteryPercent": 15, "Address": "DD-EE-FF"],
            ["Product": "Custom Sensor", "BatteryPercent": 50],
            ["Product": "Out Of Range High", "BatteryPercent": 105, "SerialNumber": "BAD-1"],
            ["Product": "Out Of Range Low", "BatteryPercent": -5, "SerialNumber": "BAD-2"],
            ["Product": "   ", "BatteryPercent": 50, "SerialNumber": "BAD-3"],
            ["Product": "Missing Percent", "SerialNumber": "BAD-4"],
        ]

        let parsed = PeripheralBatteryMonitor.parseDevices(from: entries)
        #expect(parsed.count == 4)
        #expect(parsed.map(\.name) == ["Custom Sensor", "Magic Keyboard", "Magic Mouse", "Magic Trackpad"])
        #expect(parsed[0].kind == .other)
        #expect(parsed[1].kind == .keyboard)
        #expect(parsed[2].kind == .mouse)
        #expect(parsed[3].kind == .trackpad)
        #expect(parsed[2].percentage == 42)
    }

    @Test("PeripheralBatteryMonitor low-battery dedupe and +5 hysteresis reset")
    func peripheralBatteryHysteresis() {
        let percent = OSAllocatedUnfairLock(initialState: 18)
        let monitor = PeripheralBatteryMonitor(entriesProvider: {
            [["Product": "Magic Mouse", "BatteryPercent": percent.withLock { $0 }, "SerialNumber": "MM-1"]]
        })
        monitor.lowThreshold = 20

        // First drop <= 20 fires alert
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.count == 1)
        #expect(monitor.lowBatteryAlerts[0].percentage == 18)

        // Repeated refresh while still low does not re-alert
        percent.withLock { $0 = 16 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)

        // Recovering to 25 (<= lowThreshold + 5) does not reset alert latch
        percent.withLock { $0 = 25 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)
        percent.withLock { $0 = 19 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)

        // Recovering to 26 (> lowThreshold + 5) resets alert latch so a new drop alerts again
        percent.withLock { $0 = 26 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)
        percent.withLock { $0 = 15 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.count == 1)
        #expect(monitor.lowBatteryAlerts[0].percentage == 15)

        // Threshold clamping
        monitor.lowThreshold = 1
        #expect(monitor.lowThreshold == 5)
        monitor.lowThreshold = 99
        #expect(monitor.lowThreshold == 50)
    }

    // MARK: - 8. Localizable.xcstrings Validity

    @Test("Localizable.xcstrings is valid JSON with sourceLanguage en and all 7 Tier-1 locales")
    func localizableCatalogValidity() throws {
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
        #expect(!strings.isEmpty)

        let expectedLocales: Set<String> = ["en", "es", "fr", "de", "ja", "zh-Hans", "ar"]
        var foundLocales = Set<String>()
        for (_, rawEntry) in strings {
            let entry = try #require(rawEntry as? [String: Any])
            let localizations = try #require(entry["localizations"] as? [String: Any])
            foundLocales.formUnion(localizations.keys)
        }
        #expect(expectedLocales.isSubset(of: foundLocales))
    }
}
