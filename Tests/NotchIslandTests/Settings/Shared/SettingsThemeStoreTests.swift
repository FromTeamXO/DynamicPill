import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 5 — SettingsThemeStore")
@MainActor
struct SettingsThemeStoreTests {
    @Test("SettingsThemeStore defaults to Obsidian Titanium and persists Cyber Aurora toggle")
    func themePersistence() {
        let (suiteName, defaults) = makeTestDefaults("theme")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsThemeStore(defaults: defaults)
        #expect(store.appearance == .obsidianTitanium)

        store.setAppearance(.cyberAurora)
        #expect(store.appearance == .cyberAurora)

        let reloaded = SettingsThemeStore(defaults: defaults)
        #expect(reloaded.appearance == .cyberAurora)
    }
}
