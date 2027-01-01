import Foundation

@MainActor
final class WorkspaceM3Settings: ObservableObject {
    private enum Keys {
        static let clipboardHistoryEnabled = "m3.clipboardHistoryEnabled"
        static let screenshotAutoStageEnabled = "m3.screenshotAutoStageEnabled"
        static let downloadAlertsEnabled = "m3.downloadAlertsEnabled"
        static let usbMountAlertsEnabled = "m3.usbMountAlertsEnabled"
        static let meetingKitEnabled = "m3.meetingKitEnabled"
    }

    private let defaults: UserDefaults?

    @Published private(set) var clipboardHistoryEnabled: Bool
    @Published private(set) var screenshotAutoStageEnabled: Bool
    @Published private(set) var downloadAlertsEnabled: Bool
    @Published private(set) var usbMountAlertsEnabled: Bool
    @Published private(set) var meetingKitEnabled: Bool

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        self.clipboardHistoryEnabled = Self.loadBool(Keys.clipboardHistoryEnabled, default: true, from: defaults)
        self.screenshotAutoStageEnabled = Self.loadBool(Keys.screenshotAutoStageEnabled, default: false, from: defaults)
        self.downloadAlertsEnabled = Self.loadBool(Keys.downloadAlertsEnabled, default: false, from: defaults)
        self.usbMountAlertsEnabled = Self.loadBool(Keys.usbMountAlertsEnabled, default: true, from: defaults)
        self.meetingKitEnabled = Self.loadBool(Keys.meetingKitEnabled, default: true, from: defaults)
    }

    func setClipboardHistoryEnabled(_ enabled: Bool) {
        guard clipboardHistoryEnabled != enabled else { return }
        clipboardHistoryEnabled = enabled
        defaults?.set(enabled, forKey: Keys.clipboardHistoryEnabled)
    }

    func setScreenshotAutoStageEnabled(_ enabled: Bool) {
        guard screenshotAutoStageEnabled != enabled else { return }
        screenshotAutoStageEnabled = enabled
        defaults?.set(enabled, forKey: Keys.screenshotAutoStageEnabled)
    }

    func setDownloadAlertsEnabled(_ enabled: Bool) {
        guard downloadAlertsEnabled != enabled else { return }
        downloadAlertsEnabled = enabled
        defaults?.set(enabled, forKey: Keys.downloadAlertsEnabled)
    }

    func setUSBMountAlertsEnabled(_ enabled: Bool) {
        guard usbMountAlertsEnabled != enabled else { return }
        usbMountAlertsEnabled = enabled
        defaults?.set(enabled, forKey: Keys.usbMountAlertsEnabled)
    }

    func setMeetingKitEnabled(_ enabled: Bool) {
        guard meetingKitEnabled != enabled else { return }
        meetingKitEnabled = enabled
        defaults?.set(enabled, forKey: Keys.meetingKitEnabled)
    }

    private static func loadBool(_ key: String, default fallback: Bool, from defaults: UserDefaults?) -> Bool {
        guard let defaults, defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }
}
