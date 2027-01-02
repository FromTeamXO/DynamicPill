import AppKit
import Foundation
import SwiftUI
import Testing
import CoreGraphics
@testable import NotchIsland

@Suite("Modular Notch Workspace Foundation")
@MainActor
struct WorkspaceTests {
    private func makeDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suite = "com.dev.NotchIsland.tests.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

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
        let suiteName = "migrate.\(UUID().uuidString)"
        let defaults = makeDefaults(suiteName)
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
        defaults.removePersistentDomain(forName: "com.dev.NotchIsland.tests.\(suiteName)")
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

    @Test("Multi-display resolution handles disconnect fallback and reconnect")
    func displayResolution() {
        let builtIn = DisplayInfo(
            id: 1,
            name: "Built-in",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxiliaryLeftWidth: 660,
            auxiliaryRightWidth: 660
        )
        let external = DisplayInfo(
            id: 2,
            name: "Studio Display",
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415)
        )

        #expect(builtIn.hasNotch == true)
        #expect(external.hasNotch == false)

        // Default primary
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .primary, preferredID: nil) == [builtIn])

        // Specific display connected
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .specific, preferredID: 2) == [external])

        // Specific display disconnected -> fallback to primary without forgetting preferredID
        #expect(DisplayResolver.resolve(displays: [builtIn], selection: .specific, preferredID: 2) == [builtIn])

        // Reconnected -> restores preferred display
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .specific, preferredID: 2) == [external])

        // All displays
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .allDisplays, preferredID: nil) == [builtIn, external])
    }

    @Test("Notch overlay sits flush at top edge; floating capsule insets from top")
    func anchorGeometry() {
        let notched = DisplayInfo(
            id: 1, name: "Notch",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38, auxiliaryLeftWidth: 660, auxiliaryRightWidth: 660
        )
        let notchRect = DisplayResolver.anchorRect(for: notched, capsuleSize: CGSize(width: 240, height: 32))
        #expect(notchRect.maxY == notched.frame.maxY)
        #expect(abs(notchRect.midX - notched.frame.midX) <= 1)

        let flat = DisplayInfo(
            id: 2, name: "Flat",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        let floatRect = DisplayResolver.anchorRect(for: flat, capsuleSize: CGSize(width: 200, height: 34), floatingTopInset: 6)
        #expect(floatRect.maxY == flat.frame.maxY - 6)
        #expect(abs(floatRect.midX - flat.frame.midX) <= 1)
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

    @Test("Command palette action registry filters and reuses shared handlers")
    func actionRegistryAndPalette() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dp-ws-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let model = ActivityModel(defaults: nil, trayDirectory: tempDir)

        var openedTab: ActivityTab?
        let actions = WorkspaceActionRegistry.actions(
            for: model,
            host: .init(openTab: { openedTab = $0 })
        )

        #expect(!actions.isEmpty)
        let modeMatches = WorkspaceActionRegistry.filter(actions: actions, query: "menu bar")
        #expect(modeMatches.contains(where: { $0.id == "mode.toggle" }))

        // Executing mode toggle switches shared model workspace state
        let initialMode = model.workspace.presentationMode
        modeMatches.first(where: { $0.id == "mode.toggle" })?.handler()
        #expect(model.workspace.presentationMode != initialMode)

        // Shelf open/share/remove are disabled when empty with clear reason
        let remove = actions.first(where: { $0.id == "shelf.removeLatest" })
        #expect(remove?.isEnabled == false)
        #expect(remove?.disabledReason == "File shelf is empty")

        // No invented AirDrop cancel/retry actions
        #expect(!actions.contains(where: { $0.id.lowercased().contains("cancelairdrop") || $0.id.lowercased().contains("retryairdrop") }))

        // Open Clock tab uses shared callback
        actions.first(where: { $0.id == "nav.openClock" })?.handler()
        #expect(openedTab == .clock)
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

    @Test("PremiumPalette.calmAccent clamps neon saturation and brightness and preserves fallback")
    func calmAccentClamping() {
        func hsb(_ color: Color) -> (h: Double, s: Double, b: Double) {
            let rgb = NSColor(color).usingColorSpace(.sRGB)!
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (Double(h), Double(s), Double(b))
        }

        let neon = hsb(PremiumPalette.calmAccent(from: Color(hue: 0.52, saturation: 1.0, brightness: 1.0)))
        #expect(abs(neon.h - 0.52) < 0.01)
        #expect(neon.s <= 0.6201)
        #expect(neon.b >= 0.7199 && neon.b <= 0.9001)

        let dark = hsb(PremiumPalette.calmAccent(from: Color(hue: 0.85, saturation: 0.95, brightness: 0.25)))
        #expect(abs(dark.h - 0.85) < 0.01)
        #expect(dark.s <= 0.6201)
        #expect(dark.b >= 0.7199 && dark.b <= 0.9001)

        let fallbackExpected = hsb(PremiumPalette.champagne)
        let achromaticWhite = hsb(PremiumPalette.calmAccent(from: .white, fallback: PremiumPalette.champagne))
        let achromaticGray = hsb(PremiumPalette.calmAccent(from: .gray, fallback: PremiumPalette.champagne))
        #expect(abs(achromaticWhite.h - fallbackExpected.h) < 0.01)
        #expect(abs(achromaticWhite.s - fallbackExpected.s) < 0.01)
        #expect(abs(achromaticGray.s - fallbackExpected.s) < 0.01)
        #expect(abs(achromaticGray.b - fallbackExpected.b) < 0.01)
    }
}
