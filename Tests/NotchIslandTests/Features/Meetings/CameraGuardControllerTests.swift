import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 3 — CameraGuardController")
@MainActor
struct CameraGuardControllerTests {
    @Test("Disabled by default, ignores events, and edge-detects transitions capped at 25")
    func edgeDetectionAndCap() {
        let (suiteName, defaults) = makeTestDefaults("camera-guard")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var tick = Date(timeIntervalSince1970: 1_760_000_000)
        let guardController = CameraGuardController(defaults: defaults, now: { tick })
        var callbacks: [Bool] = []
        guardController.onCameraStateChange = { callbacks.append($0) }

        #expect(guardController.isEnabled == false)
        guardController.ingestCameraState(isActive: true)
        #expect(guardController.events.isEmpty)
        #expect(callbacks.isEmpty)

        guardController.setEnabled(true)
        guardController.ingestCameraState(isActive: true)
        guardController.ingestCameraState(isActive: true) // duplicate ignored
        #expect(guardController.events.count == 1)
        #expect(guardController.isCameraInUse == true)
        #expect(callbacks == [true])

        for i in 1...30 {
            tick = tick.addingTimeInterval(Double(i))
            guardController.ingestCameraState(isActive: i % 2 == 0)
        }
        #expect(guardController.events.count == CameraGuardController.maxEvents)
        #expect(guardController.events.first?.timestamp == tick)

        guardController.setEnabled(false)
        #expect(guardController.isCameraInUse == false)
        #expect(guardController.lastAlertAt == nil)

        guardController.clearLog()
        #expect(guardController.events.isEmpty)
    }
}
