import Foundation
import os

/// Lightweight runtime localization helper backed by the 12 Tier-1 `.lproj` bundles
/// generated from `Sources/NotchIsland/Resources/Localizable.xcstrings`.
enum L10n {
    nonisolated static let overrideDefaultsKey = "app.languageOverride"

    nonisolated static let supportedLocales: [(code: String, nativeName: String)] = [
        ("en", "English"),
        ("es", "Español"),
        ("fr", "Français"),
        ("de", "Deutsch"),
        ("ja", "日本語"),
        ("zh-Hans", "简体中文"),
        ("ar", "العربية"),
        ("hi", "हिन्दी"),
        ("pt-BR", "Português"),
        ("ko", "한국어"),
        ("it", "Italiano"),
        ("ru", "Русский")
    ]

    nonisolated private static let supportedCodes: Set<String> = Set(supportedLocales.map(\.code))
    nonisolated private static let bundleCache = OSAllocatedUnfairLock<[String: Bundle]>(initialState: [:])

    static func currentLocaleCode(defaults: UserDefaults? = .standard) -> String {
        guard let raw = defaults?.string(forKey: overrideDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              supportedCodes.contains(raw) else {
            return "system"
        }
        return raw
    }

    static func tr(_ key: String, localeCode: String? = nil, bundle: Bundle = .module) -> String {
        let requested = localeCode ?? currentLocaleCode()
        let resolvedCode = resolvedLocaleCode(for: requested, in: bundle)
        let targetBundle = localizedBundle(for: resolvedCode, in: bundle) ?? bundle
        let translated = targetBundle.localizedString(forKey: key, value: key, table: nil)
        return translated.isEmpty ? key : translated
    }

    private static func resolvedLocaleCode(for requested: String, in bundle: Bundle) -> String {
        if requested != "system", supportedCodes.contains(requested) {
            return requested
        }
        let preferred = Bundle.preferredLocalizations(
            from: supportedLocales.map(\.code),
            forPreferences: Locale.preferredLanguages
        )
        if let first = preferred.first, supportedCodes.contains(first) {
            return first
        }
        let available = Bundle.preferredLocalizations(from: bundle.localizations)
        if let first = available.first, supportedCodes.contains(first) {
            return first
        }
        return "en"
    }

    private static func localizedBundle(for code: String, in bundle: Bundle) -> Bundle? {
        let cacheKey = "\(bundle.bundlePath)::\(code)"
        if let cached = bundleCache.withLock({ $0[cacheKey] }) {
            return cached
        }

        let candidates = [code, code.replacingOccurrences(of: "-", with: "_"), code.lowercased()]
        for candidate in candidates {
            if let path = bundle.path(forResource: candidate, ofType: "lproj"),
               let loaded = Bundle(path: path) {
                bundleCache.withLock { $0[cacheKey] = loaded }
                return loaded
            }
        }
        return nil
    }
}

@MainActor
final class LocalizationSettings: ObservableObject {
    @Published private(set) var languageOverride: String

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        self.languageOverride = L10n.currentLocaleCode(defaults: defaults)
    }

    func setLanguageOverride(_ code: String) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = trimmed == "system" || L10n.supportedLocales.contains(where: { $0.code == trimmed })
        let normalized = valid ? trimmed : "system"
        languageOverride = normalized
        defaults?.set(normalized, forKey: L10n.overrideDefaultsKey)
    }

    func tr(_ key: String) -> String {
        L10n.tr(key, localeCode: languageOverride)
    }
}
