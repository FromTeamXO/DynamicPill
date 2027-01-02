import Foundation
import os
import Testing
@testable import NotchIsland

@Suite("KeepAwakeController")
@MainActor
struct KeepAwakeControllerTests {
    @Test("KeepAwakeController acquire, release, toggle, idempotency, and failure handling")
    func keepAwakeLifecycle() {
        let state = OSAllocatedUnfairLock(initialState: (acquired: 0, released: [UInt32](), shouldFail: false))
        let controller = KeepAwakeController(
            acquireAssertion: {
                state.withLock { s in
                    if s.shouldFail { return nil }
                    s.acquired += 1
                    return UInt32(100 + s.acquired)
                }
            },
            releaseAssertion: { id in
                state.withLock { s in
                    s.released.append(id)
                }
            }
        )

        #expect(!controller.isActive)

        // Enabling twice only acquires once
        controller.setEnabled(true)
        #expect(controller.isActive)
        controller.setEnabled(true)
        #expect(state.withLock { $0.acquired } == 1)

        // Release twice only releases once
        controller.release()
        #expect(!controller.isActive)
        controller.release()
        #expect(state.withLock { $0.released } == [101])

        // Toggle on/off
        controller.toggle()
        #expect(controller.isActive)
        #expect(state.withLock { $0.acquired } == 2)
        controller.toggle()
        #expect(!controller.isActive)
        #expect(state.withLock { $0.released } == [101, 102])

        // Acquire failure leaves inactive
        state.withLock { $0.shouldFail = true }
        controller.setEnabled(true)
        #expect(!controller.isActive)
    }
}
