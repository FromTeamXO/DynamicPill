import Combine
import Foundation
import IOKit.pwr_mgt

@MainActor
final class KeepAwakeController: ObservableObject {
    @Published private(set) var isActive = false

    nonisolated(unsafe) private var activeAssertionID: IOPMAssertionID?
    private let acquireAssertion: () -> IOPMAssertionID?
    private let releaseAssertion: @Sendable (IOPMAssertionID) -> Void

    init(
        acquireAssertion: @escaping () -> IOPMAssertionID? = KeepAwakeController.defaultAcquire,
        releaseAssertion: @escaping @Sendable (IOPMAssertionID) -> Void = KeepAwakeController.defaultRelease
    ) {
        self.acquireAssertion = acquireAssertion
        self.releaseAssertion = releaseAssertion
    }

    deinit {
        if let id = activeAssertionID {
            releaseAssertion(id)
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard !isActive else { return }
            if let id = acquireAssertion() {
                activeAssertionID = id
                isActive = true
            }
        } else {
            release()
        }
    }

    func toggle() {
        setEnabled(!isActive)
    }

    func release() {
        guard let id = activeAssertionID else {
            if isActive { isActive = false }
            return
        }
        activeAssertionID = nil
        isActive = false
        releaseAssertion(id)
    }

    nonisolated private static func defaultAcquire() -> IOPMAssertionID? {
        var assertionID: IOPMAssertionID = 0
        let reason = "Dynamic Pill Keep Awake" as CFString
        let status = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &assertionID
        )
        return status == kIOReturnSuccess ? assertionID : nil
    }

    nonisolated private static func defaultRelease(_ id: IOPMAssertionID) {
        IOPMAssertionRelease(id)
    }
}
