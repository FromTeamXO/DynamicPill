import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 5 — LocalizationHelper")
@MainActor
struct LocalizationHelperTests {
    @Test("Supports all 12 Tier-1 locales, translates cleanly, and persists override with fallback")
    func localizationLookupAndPersistence() {
        let (suiteName, defaults) = makeTestDefaults("l10n")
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
