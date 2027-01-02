import AppKit
import Foundation

enum AlertCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case playbackState
    case trackChange
    case bluetooth
    case battery
    case downloads
    case usbMounts
    case focusTimer
    case cameraGuard
    case shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .playbackState: "Play / Pause"
        case .trackChange: "Track Change"
        case .bluetooth: "Bluetooth"
        case .battery: "Battery"
        case .downloads: "Downloads"
        case .usbMounts: "USB / DMG Mounts"
        case .focusTimer: "Focus Timer"
        case .cameraGuard: "Camera Guard"
        case .shortcuts: "Apple Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .playbackState: "playpause.fill"
        case .trackChange: "music.note"
        case .bluetooth: "headphones"
        case .battery: "battery.75percent"
        case .downloads: "arrow.down.circle.fill"
        case .usbMounts: "externaldrive.fill"
        case .focusTimer: "timer"
        case .cameraGuard: "video.badge.checkmark"
        case .shortcuts: "bolt.square.fill"
        }
    }

    var defaultEnabled: Bool {
        switch self {
        case .trackChange: false
        case .playbackState, .bluetooth, .battery, .downloads, .usbMounts, .focusTimer, .cameraGuard, .shortcuts: true
        }
    }
}

/// Centralized haptic feedback and per-category alert toggle preferences.
/// Zero background timers, zero bloat.
@MainActor
final class HapticFeedbackManager: ObservableObject {
    nonisolated static let hapticsDefaultsKey = "haptics.enabled"
    nonisolated static let alertCategoryPrefix = "alerts.category."

    @Published private(set) var hapticsEnabled: Bool
    @Published private(set) var alertCategories: [AlertCategory: Bool]

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let defaults, defaults.object(forKey: Self.hapticsDefaultsKey) != nil {
            self.hapticsEnabled = defaults.bool(forKey: Self.hapticsDefaultsKey)
        } else {
            self.hapticsEnabled = true
        }

        var loaded: [AlertCategory: Bool] = [:]
        for category in AlertCategory.allCases {
            let key = Self.defaultsKey(for: category)
            if let defaults, defaults.object(forKey: key) != nil {
                loaded[category] = defaults.bool(forKey: key)
            } else {
                loaded[category] = category.defaultEnabled
            }
        }
        self.alertCategories = loaded
    }

    nonisolated static func defaultsKey(for category: AlertCategory) -> String {
        alertCategoryPrefix + category.rawValue
    }

    func setHapticsEnabled(_ enabled: Bool) {
        hapticsEnabled = enabled
        defaults?.set(enabled, forKey: Self.hapticsDefaultsKey)
    }

    func isAlertEnabled(_ category: AlertCategory) -> Bool {
        alertCategories[category] ?? category.defaultEnabled
    }

    func setAlertEnabled(_ enabled: Bool, for category: AlertCategory) {
        alertCategories[category] = enabled
        defaults?.set(enabled, forKey: Self.defaultsKey(for: category))
    }

    func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        guard hapticsEnabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .default)
    }

    func resetDefaults() {
        setHapticsEnabled(true)
        var reset: [AlertCategory: Bool] = [:]
        for category in AlertCategory.allCases {
            let value = category.defaultEnabled
            reset[category] = value
            defaults?.set(value, forKey: Self.defaultsKey(for: category))
        }
        alertCategories = reset
    }
}
