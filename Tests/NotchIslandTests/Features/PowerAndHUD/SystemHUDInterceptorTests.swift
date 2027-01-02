import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("System HUD Media-Key Interceptor Helpers")
@MainActor
struct SystemHUDInterceptorTests {
    private func makeData1(keyCode: Int, keyState: Int) -> Int {
        ((keyCode & 0xFFFF) << 16) | ((keyState & 0xFF) << 8)
    }

    @Test("parseSystemDefinedKey matches the 5 Volume & Brightness keys on down/up and ignores everything else")
    func parseSystemDefinedKeyBehavior() {
        let cases: [(Int, SystemHUDMonitor.MediaKeyAction)] = [
            (0, .volumeUp),
            (1, .volumeDown),
            (7, .mute),
            (2, .brightnessUp),
            (3, .brightnessDown)
        ]

        for (keyCode, expectedAction) in cases {
            let down = SystemHUDMonitor.parseSystemDefinedKey(subtype: 8, data1: makeData1(keyCode: keyCode, keyState: 0x0A))
            #expect(down?.action == expectedAction)
            #expect(down?.isKeyDown == true)

            let up = SystemHUDMonitor.parseSystemDefinedKey(subtype: 8, data1: makeData1(keyCode: keyCode, keyState: 0x0B))
            #expect(up?.action == expectedAction)
            #expect(up?.isKeyDown == false)
        }

        // Non-media subtype must pass through untouched.
        #expect(SystemHUDMonitor.parseSystemDefinedKey(subtype: 7, data1: makeData1(keyCode: 0, keyState: 0x0A)) == nil)
        #expect(SystemHUDMonitor.parseSystemDefinedKey(subtype: 0, data1: makeData1(keyCode: 2, keyState: 0x0A)) == nil)

        // Media playback and keyboard backlight keys must pass through untouched.
        for ignoredCode in [16, 17, 18, 21, 22, 99] {
            #expect(SystemHUDMonitor.parseSystemDefinedKey(subtype: 8, data1: makeData1(keyCode: ignoredCode, keyState: 0x0A)) == nil)
            #expect(SystemHUDMonitor.parseSystemDefinedKey(subtype: 8, data1: makeData1(keyCode: ignoredCode, keyState: 0x0B)) == nil)
        }

        // Unknown keyState must return nil.
        #expect(SystemHUDMonitor.parseSystemDefinedKey(subtype: 8, data1: makeData1(keyCode: 0, keyState: 0x00)) == nil)
        #expect(SystemHUDMonitor.parseSystemDefinedKey(subtype: 8, data1: makeData1(keyCode: 0, keyState: 0x0C)) == nil)
    }

    @Test("stepDelta uses 1/16 normally and 1/64 only when Option+Shift are both held")
    func stepDeltaPrecision() {
        let normal: Float = 1.0 / 16.0
        let fine: Float = 1.0 / 64.0

        #expect(abs(SystemHUDMonitor.stepDelta(for: []) - normal) < 0.00001)
        #expect(abs(SystemHUDMonitor.stepDelta(for: [.maskAlternate]) - normal) < 0.00001)
        #expect(abs(SystemHUDMonitor.stepDelta(for: [.maskShift]) - normal) < 0.00001)
        #expect(abs(SystemHUDMonitor.stepDelta(for: [.maskCommand]) - normal) < 0.00001)
        #expect(abs(SystemHUDMonitor.stepDelta(for: [.maskAlternate, .maskShift]) - fine) < 0.00001)
    }

    @Test("steppedLevel clamps cleanly to 0...1 and adjusts accurately without drift")
    func steppedLevelClamping() {
        #expect(abs(SystemHUDMonitor.steppedLevel(current: 0.5, delta: 1.0 / 16.0) - 0.5625) < 0.0001)
        #expect(abs(SystemHUDMonitor.steppedLevel(current: 0.5, delta: -1.0 / 16.0) - 0.4375) < 0.0001)
        #expect(SystemHUDMonitor.steppedLevel(current: 0.98, delta: 1.0 / 16.0) == 1.0)
        #expect(SystemHUDMonitor.steppedLevel(current: 0.02, delta: -1.0 / 16.0) == 0.0)
        #expect(SystemHUDMonitor.steppedLevel(current: 1.0, delta: 1.0 / 64.0) == 1.0)
        #expect(SystemHUDMonitor.steppedLevel(current: 0.0, delta: -1.0 / 64.0) == 0.0)

        let monitor = SystemHUDMonitor(observeSystem: false)
        #expect(monitor.mediaKeyTapActive == false)
    }
}
