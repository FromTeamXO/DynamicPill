import Foundation
import Testing
@testable import NotchIsland

@Suite("MicrophoneActivity")
@MainActor
struct MicrophoneActivityTests {
    @Test("MicrophoneActivity rejects system daemons and allows real meeting apps")
    func microphoneActivityRejectsSystemDaemons() {
        #expect(MicrophoneActivity.isClient(name: "\u{200E}", identifier: "com.apple.MediaRemoteUIService") == false)
        #expect(MicrophoneActivity.isClient(name: "Control Center", identifier: "com.apple.controlcenter") == false)
        #expect(MicrophoneActivity.isClient(name: "replayd", identifier: "com.apple.replayd") == false)
        #expect(MicrophoneActivity.isClient(name: "zoom.us", identifier: "us.zoom.xos") == true)
        #expect(MicrophoneActivity.isClient(name: "Google Chrome", identifier: "com.google.Chrome") == true)
    }
}
