import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

private func makeWave5TempDirectory(prefix: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeWave5Defaults(_ prefix: String) -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.dev.NotchIsland.tests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (suiteName, defaults)
}

@Suite("Wave 5 — WindowDragSnapMonitor")
@MainActor
struct WindowDragSnapMonitorTests {
    @Test("Trigger band and even 6-zone mapping behave accurately")
    func geometryHelpers() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: 720, y: 895), screenFrame: screen) == true)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: 720, y: 886), screenFrame: screen) == true)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: 720, y: 860), screenFrame: screen) == false)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: -5, y: 895), screenFrame: screen) == false)

        let strip = CGRect(x: 500, y: 800, width: 600, height: 54)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 520, y: 820), in: strip) == .leftHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 650, y: 820), in: strip) == .rightHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 750, y: 820), in: strip) == .topHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 850, y: 820), in: strip) == .bottomHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 950, y: 820), in: strip) == .maximize)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 1080, y: 820), in: strip) == .center70)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 400, y: 820), in: strip) == nil)
    }

    @Test("Denied trust fails closed and simulated drag/drop fires hover and snap callbacks")
    func trustAndSimulation() {
        let (suiteName, defaults) = makeWave5Defaults("dragsnap")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let denied = WindowDragSnapMonitor(defaults: defaults, trustCheck: { false }, installMonitors: false)
        denied.setEnabled(true)
        #expect(denied.permissionDenied == true)
        #expect(denied.isEnabled == false)

        let allowed = WindowDragSnapMonitor(defaults: defaults, trustCheck: { true }, installMonitors: false)
        var hoverEvents: [WindowSnapZone?] = []
        var snapEvents: [WindowSnapZone] = []
        allowed.onHoverZoneChanged = { hoverEvents.append($0) }
        allowed.onSnapRequested = { snapEvents.append($0) }

        allowed.setEnabled(true)
        #expect(allowed.isEnabled == true)

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let strip = CGRect(x: 500, y: 800, width: 600, height: 54)
        allowed.simulateDragPoint(CGPoint(x: 720, y: 895), screenFrame: screen, overlayRect: strip)
        #expect(allowed.isDraggingNearNotch == true)

        allowed.simulateDragPoint(CGPoint(x: 520, y: 820), screenFrame: screen, overlayRect: strip)
        #expect(allowed.hoveredZone == .leftHalf)
        #expect(hoverEvents.contains(.leftHalf))

        allowed.simulateMouseUp()
        #expect(snapEvents == [.leftHalf])
        #expect(allowed.isDraggingNearNotch == false)
        #expect(allowed.hoveredZone == nil)
    }
}

@Suite("Wave 5 — LocalizationHelper")
@MainActor
struct LocalizationHelperTests {
    @Test("Supports all 12 Tier-1 locales, translates cleanly, and persists override with fallback")
    func localizationLookupAndPersistence() {
        let (suiteName, defaults) = makeWave5Defaults("l10n")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(L10n.supportedLocales.count == 12)
        for code in ["hi", "ja", "es", "en"] {
            let value = L10n.tr("Tools", localeCode: code)
            #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        #expect(L10n.tr("NoSuchKey.XYZ", localeCode: "en") == "NoSuchKey.XYZ")

        let settings = LocalizationSettings(defaults: defaults)
        #expect(settings.languageOverride == "system")

        settings.setLanguageOverride("hi")
        #expect(settings.languageOverride == "hi")

        let reloaded = LocalizationSettings(defaults: defaults)
        #expect(reloaded.languageOverride == "hi")

        reloaded.setLanguageOverride("xx-INVALID")
        #expect(reloaded.languageOverride == "system")
    }
}

@Suite("Wave 5 — Haptics and Settings Theme")
@MainActor
struct HapticsAndThemeTests {
    @Test("HapticFeedbackManager persists toggles and resets to agreed defaults")
    func hapticsDefaultsAndReset() {
        let (suiteName, defaults) = makeWave5Defaults("haptics")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = HapticFeedbackManager(defaults: defaults)
        #expect(manager.hapticsEnabled == true)
        #expect(manager.isAlertEnabled(.trackChange) == false)
        for category in AlertCategory.allCases where category != .trackChange {
            #expect(manager.isAlertEnabled(category) == true)
        }

        manager.setHapticsEnabled(false)
        manager.setAlertEnabled(true, for: .trackChange)
        manager.setAlertEnabled(false, for: .downloads)

        let reloaded = HapticFeedbackManager(defaults: defaults)
        #expect(reloaded.hapticsEnabled == false)
        #expect(reloaded.isAlertEnabled(.trackChange) == true)
        #expect(reloaded.isAlertEnabled(.downloads) == false)

        reloaded.resetDefaults()
        #expect(reloaded.hapticsEnabled == true)
        #expect(reloaded.isAlertEnabled(.trackChange) == false)
        #expect(reloaded.isAlertEnabled(.downloads) == true)
    }

    @Test("SettingsThemeStore defaults to Obsidian Titanium and persists Cyber Aurora toggle")
    func themePersistence() {
        let (suiteName, defaults) = makeWave5Defaults("theme")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsThemeStore(defaults: defaults)
        #expect(store.appearance == .obsidianTitanium)

        store.setAppearance(.cyberAurora)
        #expect(store.appearance == .cyberAurora)

        let reloaded = SettingsThemeStore(defaults: defaults)
        #expect(reloaded.appearance == .cyberAurora)
    }
}

@Suite("Wave 5 — Clipboard Power Upgrades")
@MainActor
struct ClipboardPowerUpgradeTests {
    @Test("Pin protects from eviction, sorts first, clearUnpinned preserves pinned, and concealed items stay excluded")
    func pinEvictionAndPrivacy() throws {
        let manager = ClipboardHistoryManager()
        let pb = NSPasteboard(name: NSPasteboard.Name("dp.test.clip.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }

        // Concealed password-manager entry must still be rejected.
        pb.clearContents()
        pb.setString("secret-pass", forType: .string)
        pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        manager.captureCurrent(from: pb)
        #expect(manager.entries.isEmpty)

        // First real text entry gets pinned and survives overflow eviction.
        pb.clearContents()
        pb.setString("Pinned Anchor", forType: .string)
        manager.captureCurrent(from: pb)
        let pinnedID = try #require(manager.entries.first?.id)
        manager.togglePin(id: pinnedID)
        #expect(manager.entries.first?.isPinned == true)

        for i in 0..<(ClipboardHistoryManager.maxEntries + 5) {
            pb.clearContents()
            pb.setString("Item \(i)", forType: .string)
            manager.captureCurrent(from: pb)
        }
        #expect(manager.entries.count == ClipboardHistoryManager.maxEntries)
        #expect(manager.entries.first?.id == pinnedID)

        // Plain-text copy writes to isolated pasteboard.
        let copyPB = NSPasteboard(name: NSPasteboard.Name("dp.test.clipcopy.\(UUID().uuidString)"))
        defer { copyPB.releaseGlobally() }
        #expect(manager.copyPlainText(id: pinnedID, pasteboard: copyPB) == true)
        #expect(copyPB.string(forType: .string) == "Pinned Anchor")

        // Export writes 0600 contained file.
        let exportDir = try makeWave5TempDirectory(prefix: "clip-export")
        defer { try? FileManager.default.removeItem(at: exportDir) }
        let exported = try #require(manager.exportEntryToFileURL(id: pinnedID, in: exportDir))
        let canonicalPrefix = exportDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        #expect(exported.path.hasPrefix(canonicalPrefix))
        #expect(exported.pathExtension == "txt")
        let attrs = try FileManager.default.attributesOfItem(atPath: exported.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        // Clear unpinned preserves pinned entry only.
        manager.clearUnpinned()
        #expect(manager.entries.count == 1)
        #expect(manager.entries.first?.id == pinnedID)
    }
}

@Suite("Wave 5 — WhatsApp Media Detection")
struct WhatsAppMediaDetectionTests {
    @Test("Matches official WhatsApp desktop bundles and web.whatsapp.com while rejecting spoof hosts")
    func whatsappBundleAndHostDetection() {
        #expect(MediaPlatformTheme.isWhatsAppBundle("net.whatsapp.WhatsApp") == true)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.whatsapp.WhatsApp") == true)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.whatsapp.desktop") == true)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.spotify.client") == false)
        #expect(MediaPlatformTheme.isWhatsAppBundle("com.apple.Music") == false)

        let desktop = MediaPlatformTheme.detect(
            bundleID: "net.whatsapp.WhatsApp",
            appName: "WhatsApp",
            title: "WhatsApp",
            artist: "Status",
            album: "",
            host: nil
        )
        #expect(desktop?.displayName == "WhatsApp")

        let web = MediaPlatformTheme.detect(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Status",
            artist: "",
            album: "",
            host: "web.whatsapp.com"
        )
        #expect(web?.displayName == "WhatsApp")

        let spoof = MediaPlatformTheme.detect(
            bundleID: "com.google.Chrome",
            appName: "Google Chrome",
            title: "Video",
            artist: "",
            album: "",
            host: "evilwhatsapp.com"
        )
        #expect(spoof?.id != "whatsapp")
    }
}
