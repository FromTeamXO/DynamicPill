import Foundation
import Testing
@testable import NotchIsland

@Suite("Multi-Tap Actions (Free Plan)")
@MainActor
struct MultiTapControllerTests {
    @Test("Default bindings match 1=Island, 2=Mini Settings, 3..5=Off")
    func defaultBindings() {
        let suite = "dp.multitap.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = MultiTapController(defaults: defaults)
        #expect(controller.action(for: 1) == .toggleIsland)
        #expect(controller.action(for: 2) == .miniSettings)
        #expect(controller.action(for: 3) == .none)
        #expect(controller.action(for: 4) == .none)
        #expect(controller.action(for: 5) == .none)
        #expect(controller.maxConfiguredTap == 2)
    }

    @Test("Custom 3, 4, and 5 tap bindings persist and reset cleanly")
    func persistenceAndReset() {
        let suite = "dp.multitap.persist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let controller = MultiTapController(defaults: defaults)
        controller.setAction(.cameraMirror, for: 3)
        controller.setAction(.teleprompter, for: 4)
        controller.setAction(.toggleMicMute, for: 5)
        #expect(controller.maxConfiguredTap == 5)

        let reloaded = MultiTapController(defaults: defaults)
        #expect(reloaded.action(for: 3) == .cameraMirror)
        #expect(reloaded.action(for: 4) == .teleprompter)
        #expect(reloaded.action(for: 5) == .toggleMicMute)

        reloaded.resetDefaults()
        #expect(reloaded.action(for: 2) == .miniSettings)
        #expect(reloaded.action(for: 3) == .none)
        #expect(reloaded.action(for: 5) == .none)
        #expect(reloaded.maxConfiguredTap == 2)
    }

    @Test("MultiTapDetector fires immediately at maxConfiguredTap and waits otherwise")
    func detectorTimingLogic() {
        var detector = MultiTapDetector(tapWindow: 0.26)

        // Single-tap-only config fires with zero wait.
        #expect(detector.registerTap(at: 1.0, maxConfiguredTap: 1) == .fireNow(count: 1))

        // With 1..3 configured, taps 1 and 2 wait; tap 3 fires immediately.
        #expect(detector.registerTap(at: 2.0, maxConfiguredTap: 3) == .wait(count: 1, delay: 0.26))
        #expect(detector.registerTap(at: 2.1, maxConfiguredTap: 3) == .wait(count: 2, delay: 0.26))
        #expect(detector.registerTap(at: 2.2, maxConfiguredTap: 3) == .fireNow(count: 3))

        // After firing, next tap starts fresh at count 1.
        #expect(detector.registerTap(at: 2.25, maxConfiguredTap: 2) == .wait(count: 1, delay: 0.26))
        #expect(detector.flush() == 1)
        #expect(detector.flush() == nil)
    }

    @Test("MultiTapDetector resets sequence when gap exceeds tapWindow")
    func detectorTimeoutResetsCount() {
        var detector = MultiTapDetector(tapWindow: 0.26)
        #expect(detector.registerTap(at: 10.0, maxConfiguredTap: 5) == .wait(count: 1, delay: 0.26))
        #expect(detector.registerTap(at: 10.1, maxConfiguredTap: 5) == .wait(count: 2, delay: 0.26))
        // Gap > 0.26s resets back to tap 1.
        #expect(detector.registerTap(at: 10.6, maxConfiguredTap: 5) == .wait(count: 1, delay: 0.26))
        #expect(detector.count == 1)
    }
}
