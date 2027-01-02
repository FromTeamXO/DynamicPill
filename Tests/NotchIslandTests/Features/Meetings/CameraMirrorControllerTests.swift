import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 2 — CameraMirrorController")
@MainActor
struct CameraMirrorControllerTests {
    @Test("Denied authorization keeps capture stopped while exposing denied state")
    func deniedAuthPreventsCapture() {
        let controller = CameraMirrorController(authStatusProvider: { .denied }, startHardware: false)
        #expect(controller.permissionState == .denied)
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)

        controller.open()
        #expect(controller.permissionState == .denied)
        #expect(controller.isRunning == false)
        #expect(controller.isOpen == true) // keeps denied-permission settings overlay visible
        #expect(controller.errorMessage == nil)

        controller.close()
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)
    }

    @Test("Authorized controller opens cleanly without hardware and closes idempotently")
    func authorizedOpenAndIdempotentClose() {
        let controller = CameraMirrorController(authStatusProvider: { .authorized }, startHardware: false)
        controller.toggle()
        #expect(controller.isOpen == true)
        #expect(controller.isRunning == true)
        #expect(controller.errorMessage == nil)

        controller.close()
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)

        controller.close() // idempotent second call
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)
    }
}
