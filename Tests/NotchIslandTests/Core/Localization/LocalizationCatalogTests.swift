import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 4 — Localization Catalog")
struct LocalizationWave4Tests {
    @Test("Localizable.xcstrings contains >= 40 keys translated across all 12 Tier-1 locales")
    func allTwelveLocalesTranslated() throws {
        let url = repoRootURL(from: #filePath)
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

@Suite("Milestone 2 — Localization Catalog")
struct LocalizationMilestone2Tests {
    @Test("Localizable.xcstrings is valid JSON with sourceLanguage en and all 7 Tier-1 locales")
    func localizableCatalogValidity() throws {
        let url = repoRootURL(from: #filePath)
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

@Suite("Wave 6A — Localization Expansion")
struct LocalizationWave6ATests {
    @Test("Localizable.xcstrings includes File Tray and Clock across all 12 Tier-1 locales (>= 42 keys)")
    func expandedCatalogValidity() throws {
        let url = repoRootURL(from: #filePath)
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
