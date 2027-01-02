import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 6B — LiveMeetingStudioController")
@MainActor
struct LiveMeetingStudioTests {
    @Test("Recognizes known meeting apps and formats elapsed durations safely")
    func recognitionAndFormatting() {
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "us.zoom.xos")?.displayName == "Zoom")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "COM.APPLE.FACETIME")?.displayName == "FaceTime")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.microsoft.teams2")?.displayName == "Microsoft Teams")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.cisco.webexmeetingsapp")?.displayName == "Webex")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.tinyspeck.slackmacgap")?.displayName == "Slack Huddle")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.hnc.Discord")?.displayName == "Discord")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.google.Chrome")?.displayName == "Browser Call")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.apple.Safari")?.displayName == "Browser Call")
        #expect(LiveMeetingStudioController.recognizeMeetingApp(bundleID: "com.example.unknown") == nil)

        #expect(LiveMeetingStudioController.formatElapsed(0) == "0:00")
        #expect(LiveMeetingStudioController.formatElapsed(12 * 60 + 44) == "12:44")
        #expect(LiveMeetingStudioController.formatElapsed(3600 + 5 * 60 + 12) == "1:05:12")
        #expect(LiveMeetingStudioController.formatElapsed(-10) == "0:00")
        #expect(LiveMeetingStudioController.formatElapsed(.nan) == "0:00")
        #expect(LiveMeetingStudioController.formatElapsed(.infinity) == "0:00")
    }

    @Test("ingestSensorState preserves callStartedAt across mute/unmute and clears when idle")
    func sensorTransitions() {
        var now = Date(timeIntervalSince1970: 1_760_000_000)
        let studio = LiveMeetingStudioController(now: { now })

        studio.ingestSensorState(isMicActive: false, isCameraActive: false, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == false)

        studio.ingestSensorState(isMicActive: true, isCameraActive: true, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == true)
        #expect(studio.activeCallAppName == "Zoom")
        let started = studio.callStartedAt

        now = now.addingTimeInterval(125)
        // Simulate muting mic while camera stays active — timer must not reset.
        studio.ingestSensorState(isMicActive: false, isCameraActive: true, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == true)
        #expect(studio.callStartedAt == started)
        #expect(studio.elapsedLabel() == "2:05")

        // Both sensors off ends call cleanly.
        studio.ingestSensorState(isMicActive: false, isCameraActive: false, activeBundleIDs: ["us.zoom.xos"])
        #expect(studio.isInCall == false)
        #expect(studio.callStartedAt == nil)
        #expect(studio.activeCallAppName == nil)
    }
}
