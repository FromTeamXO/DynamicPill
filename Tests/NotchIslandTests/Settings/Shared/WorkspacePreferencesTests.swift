import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("WorkspacePreferences")
@MainActor
struct WorkspacePreferencesTests {
    @Test("Defaults match agreed Milestone 1 behavior")
    func defaultsMatchSpec() {
        let prefs = WorkspacePreferences(defaults: nil)
        #expect(prefs.presentationMode == .notch)
        #expect(prefs.compactLayout == .multipleIndicators)
        #expect(prefs.orderMode == .fixed)
        #expect(prefs.displaySelection == .primary)
        #expect(prefs.hideInFullscreen == true)
        #expect(prefs.commandPaletteShortcut == .defaultCommandPalette)
        #expect(prefs.commandPaletteShortcut.displayString == "⌃⌥K")
        for id in WorkspaceModuleID.allCases {
            #expect(prefs.isEnabled(id) == true)
            #expect(prefs.alwaysShow(id) == false)
            #expect(prefs.briefAlertsEnabled(id) == true)
        }
    }


    @Test("Preferences persist across relaunch and migrate legacy keys")
    func persistenceAndMigration() {
        let (suiteName, defaults) = makeTestDefaults("migrate")
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "alwaysShowBattery")
        defaults.set(false, forKey: "lyricsEnabled")

        let migrated = WorkspacePreferences(defaults: defaults)
        #expect(migrated.alwaysShow(.power) == true)
        #expect(migrated.isEnabled(.lyrics) == false)

        migrated.setPresentationMode(.menuBar)
        migrated.setCompactLayout(.singleMain)
        migrated.setOrderMode(.automaticPriority)
        migrated.setDisplaySelection(.specific)
        migrated.setPreferredDisplayID(42)
        migrated.setHideInFullscreen(false)
        migrated.setAlwaysShow(true, for: .clock)
        migrated.setEnabled(false, for: .fileTray)
        migrated.moveModule(.clock, offset: -1, inPriorityOrder: false)

        let reloaded = WorkspacePreferences(defaults: defaults)
        #expect(reloaded.presentationMode == .menuBar)
        #expect(reloaded.compactLayout == .singleMain)
        #expect(reloaded.orderMode == .automaticPriority)
        #expect(reloaded.displaySelection == .specific)
        #expect(reloaded.preferredDisplayID == 42)
        #expect(reloaded.hideInFullscreen == false)
        #expect(reloaded.alwaysShow(.clock) == true)
        #expect(reloaded.isEnabled(.fileTray) == false)
        #expect(reloaded.fixedOrder.first == .clock)
    }


    @Test("Inactive indicators hide unless Always Show is enabled")
    func inactiveVisibility() {
        let prefs = WorkspacePreferences(defaults: nil)
        #expect(prefs.visibleCompactModules(active: []).isEmpty)

        prefs.setAlwaysShow(true, for: .power)
        #expect(prefs.visibleCompactModules(active: []) == [.power])

        prefs.setEnabled(false, for: .power)
        #expect(prefs.visibleCompactModules(active: [.power]).isEmpty)
    }


    @Test("Fixed order vs automatic priority and tie-breaking")
    func orderingAndTieBreaking() {
        let prefs = WorkspacePreferences(defaults: nil)
        prefs.setFixedOrder([.music, .fileTray, .clock, .power, .lyrics, .systemHUD])
        prefs.setAutomaticPriorityOrder([.clock, .power, .music, .fileTray, .lyrics, .systemHUD])

        // Fixed order preserves user order
        prefs.setOrderMode(.fixed)
        #expect(prefs.visibleCompactModules(active: [.music, .clock, .power]) == [.music, .clock, .power])

        // Automatic priority sorts active modules by priority order
        prefs.setOrderMode(.automaticPriority)
        #expect(prefs.visibleCompactModules(active: [.music, .clock, .power]) == [.clock, .power, .music])

        // Single main activity returns only the top item
        prefs.setCompactLayout(.singleMain)
        #expect(prefs.visibleCompactModules(active: [.music, .clock, .power]) == [.clock])

        // Active items beat inactive Always Show items in automatic priority
        prefs.setCompactLayout(.multipleIndicators)
        prefs.setAlwaysShow(true, for: .clock)
        #expect(prefs.visibleCompactModules(active: [.music]) == [.music, .clock])
    }


    @Test("Transient alerts respect per-module toggle, fullscreen, drag, and command entry")
    func transientAlertGating() {
        let prefs = WorkspacePreferences(defaults: nil)
        #expect(prefs.shouldShowTransientAlert(for: .power, isFullscreenHidden: false, isDragActive: false, isCommandEntryActive: false) == true)
        #expect(prefs.shouldShowTransientAlert(for: .power, isFullscreenHidden: true, isDragActive: false, isCommandEntryActive: false) == false)
        #expect(prefs.shouldShowTransientAlert(for: .power, isFullscreenHidden: false, isDragActive: true, isCommandEntryActive: false) == false)
        #expect(prefs.shouldShowTransientAlert(for: .power, isFullscreenHidden: false, isDragActive: false, isCommandEntryActive: true) == false)

        prefs.setBriefAlertsEnabled(false, for: .power)
        #expect(prefs.shouldShowTransientAlert(for: .power, isFullscreenHidden: false, isDragActive: false, isCommandEntryActive: false) == false)
    }


    @Test("Track-change notifications default off and persist; dropdown payload supports artwork")
    func trackChangeAlertsAndDropdownPayload() {
        let suiteName = "dp.trackalerts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = WorkspacePreferences(defaults: defaults)
        #expect(prefs.trackChangeAlertsEnabled == false)
        prefs.setTrackChangeAlertsEnabled(true)
        #expect(prefs.trackChangeAlertsEnabled == true)

        let reloaded = WorkspacePreferences(defaults: defaults)
        #expect(reloaded.trackChangeAlertsEnabled == true)

        let compact = NotificationDropdownPayload(id: "c", iconName: "bell.fill", title: "Hi")
        #expect(compact.preferredCardHeight == 52)
        #expect(compact.preferredCardWidth == 278)

        let level = NotificationDropdownPayload(id: "v", iconName: "speaker.wave.2.fill", title: "Volume", progress: 0.5)
        #expect(level.preferredCardHeight == 44)
        #expect(level.preferredCardWidth == 264)

        let battery = NotificationDropdownPayload(id: "b", iconName: "airpodspro", title: "AirPods Pro", subtitle: "Connected", batteryPercent: 84)
        #expect(battery.preferredCardHeight == 56)
        #expect(battery.preferredCardWidth == 288)

        let art = NSImage(size: NSSize(width: 40, height: 40))
        let noArt = NotificationDropdownPayload(id: "t", iconName: "music.note", title: "Song", subtitle: "Artist")
        #expect(noArt.preferredCardHeight == 56)
        #expect(noArt.preferredCardWidth == 286)
        let withArt = NotificationDropdownPayload(id: "t", iconName: "music.note", artwork: art, title: "Song", subtitle: "Artist")
        #expect(withArt.preferredCardHeight == 60)
        #expect(withArt.preferredCardWidth == 300)
        #expect(withArt != noArt)
    }


    @Test("WorkspacePreferences persists M2 settings, clamps ranges, and sanitizes detached tabs")
    func workspacePreferencesM2() {
        let (suiteName, defaults) = makeTestDefaults("m2.prefs")
        defer { defaults.removePersistentDomain(forName: suiteName) }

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
}
