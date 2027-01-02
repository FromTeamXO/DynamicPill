import Foundation
import Testing
@testable import NotchIsland

@Suite("Global Audio Output Monitor")
@MainActor
struct GlobalAudioOutputTests {
    private func waitUntil(
        timeout: Duration = .seconds(2),
        pollInterval: Duration = .milliseconds(10),
        condition: @MainActor () -> Bool
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while clock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: pollInterval)
        }
        await Task.yield()
        return condition()
    }

    @Test("Turns active immediately on unmuted output")
    func immediateOn() {
        let monitor = GlobalAudioOutputMonitor(observeSystem: false, offDebounceSeconds: 0.06)
        #expect(monitor.isAudioOutputActive == false)

        monitor.ingestRunningState(true, isMuted: false)
        #expect(monitor.isAudioOutputActive == true)
    }

    @Test("Muted output stays inactive and triggers debounced off")
    func mutedOutputSuppressesActive() async {
        let monitor = GlobalAudioOutputMonitor(observeSystem: false, offDebounceSeconds: 0.06)
        monitor.ingestRunningState(true, isMuted: true)
        #expect(monitor.isAudioOutputActive == false)

        monitor.ingestRunningState(true, isMuted: false)
        #expect(monitor.isAudioOutputActive == true)

        monitor.ingestRunningState(true, isMuted: true)
        #expect(monitor.isAudioOutputActive == true) // still debouncing
        let turnedOff = await waitUntil { !monitor.isAudioOutputActive }
        #expect(turnedOff == true)
    }

    @Test("Debounced off waits and quick restart cancels pending off without flickering")
    func debouncedOffAndCancellation() async {
        let monitor = GlobalAudioOutputMonitor(observeSystem: false, offDebounceSeconds: 0.08)
        monitor.ingestRunningState(true)
        #expect(monitor.isAudioOutputActive == true)

        // Drop briefly then resume before debounce elapses.
        monitor.ingestRunningState(false)
        #expect(monitor.isAudioOutputActive == true)
        try? await Task.sleep(for: .milliseconds(25))
        monitor.ingestRunningState(true)
        try? await Task.sleep(for: .milliseconds(110))
        #expect(monitor.isAudioOutputActive == true)

        // Now drop permanently and verify debounce completes.
        monitor.ingestRunningState(false)
        let turnedOff = await waitUntil { !monitor.isAudioOutputActive }
        #expect(turnedOff == true)
    }

    @Test("stop resets immediately and cancels pending debounce task")
    func stopResetsImmediately() {
        let monitor = GlobalAudioOutputMonitor(observeSystem: false, offDebounceSeconds: 1.0)
        monitor.ingestRunningState(true)
        #expect(monitor.isAudioOutputActive == true)

        monitor.ingestRunningState(false)
        #expect(monitor.isAudioOutputActive == true) // waiting on 1.0s debounce

        monitor.stop()
        #expect(monitor.isAudioOutputActive == false)
    }
}
