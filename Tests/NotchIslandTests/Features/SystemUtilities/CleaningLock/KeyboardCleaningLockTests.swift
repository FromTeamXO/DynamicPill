import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 1 — KeyboardCleaningLock")
@MainActor
struct KeyboardCleaningLockTests {
    @Test("Clamps duration and matches emergency unlock chord accurately")
    func clampingAndEmergencyChord() {
        #expect(KeyboardCleaningLock.clampedDuration(1) == 15)
        #expect(KeyboardCleaningLock.clampedDuration(60) == 60)
        #expect(KeyboardCleaningLock.clampedDuration(999) == 300)

        let lock = KeyboardCleaningLock(trustCheck: { false }, installTap: false)
        lock.defaultDuration = 5
        #expect(lock.defaultDuration == 15)
        lock.defaultDuration = 500
        #expect(lock.defaultDuration == 300)

        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: .maskCommand) == true)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: [.maskCommand, .maskShift]) == true)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: .maskAlternate) == false)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 53, flags: []) == false)
        #expect(KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: 49, flags: .maskCommand) == false)
    }

    @Test("Fails closed when Accessibility permission is denied")
    func deniedTrustFailsClosed() {
        let lock = KeyboardCleaningLock(trustCheck: { false }, installTap: false)
        let started = lock.start(duration: 45)
        #expect(started == false)
        #expect(lock.permissionDenied == true)
        #expect(lock.isLocked == false)
        #expect(lock.remainingSeconds == 0)
    }

    @Test("Starts countdown without real tap and unlocks idempotently")
    func startAndIdempotentUnlock() {
        let lock = KeyboardCleaningLock(trustCheck: { true }, installTap: false)
        let started = lock.start(duration: 400)
        #expect(started == true)
        #expect(lock.permissionDenied == false)
        #expect(lock.isLocked == true)
        #expect(lock.totalDuration == 300)
        #expect(lock.remainingSeconds == 300)

        lock.unlock()
        #expect(lock.isLocked == false)
        #expect(lock.remainingSeconds == 0)

        lock.unlock() // idempotent second call
        #expect(lock.isLocked == false)
        #expect(lock.remainingSeconds == 0)
    }
}
