import Foundation
import Testing
@testable import NotchIsland

@Suite("WorkspaceM3Settings")
@MainActor
struct WorkspaceM3SettingsTests {
    @Test("WorkspaceM3Settings defaults and persistence round-trip")
    func workspaceM3SettingsPersistence() {
        let (suiteName, defaults) = makeTestDefaults("m3.m3settings")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = WorkspaceM3Settings(defaults: defaults)
        #expect(settings.clipboardHistoryEnabled == true)
        #expect(settings.screenshotAutoStageEnabled == false)
        #expect(settings.downloadAlertsEnabled == false)
        #expect(settings.usbMountAlertsEnabled == true)
        #expect(settings.meetingKitEnabled == true)

        settings.setClipboardHistoryEnabled(false)
        settings.setScreenshotAutoStageEnabled(true)
        settings.setDownloadAlertsEnabled(true)
        settings.setUSBMountAlertsEnabled(false)
        settings.setMeetingKitEnabled(false)

        let reloaded = WorkspaceM3Settings(defaults: defaults)
        #expect(reloaded.clipboardHistoryEnabled == false)
        #expect(reloaded.screenshotAutoStageEnabled == true)
        #expect(reloaded.downloadAlertsEnabled == true)
        #expect(reloaded.usbMountAlertsEnabled == false)
        #expect(reloaded.meetingKitEnabled == false)
    }
}
