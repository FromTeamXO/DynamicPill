import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("KnockDetector")
@MainActor
struct KnockDetectorTests {
    private func send(
        _ detector: inout KnockDetector,
        flags: NSEvent.ModifierFlags,
        isKeyDown: Bool = false,
        timestamp: TimeInterval,
        modifier: KnockModifier,
        maxInterval: TimeInterval = 0.35
    ) -> Bool {
        detector.process(
            flags: flags,
            isKeyDown: isKeyDown,
            timestamp: timestamp,
            modifier: modifier,
            maxInterval: maxInterval
        )
    }

    @Test("KnockDetector detects clean double-tap within maxInterval")
    func knockCleanDoubleTap() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .option)
        let e2 = send(&detector, flags: [], timestamp: 1.08, modifier: .option)
        let e3 = send(&detector, flags: .option, timestamp: 1.18, modifier: .option)
        let e4 = send(&detector, flags: [], timestamp: 1.26, modifier: .option)
        #expect(!e1 && !e2 && !e3 && e4)

        // Consumed sequence must not trigger on a single subsequent tap
        let e5 = send(&detector, flags: .option, timestamp: 1.32, modifier: .option)
        let e6 = send(&detector, flags: [], timestamp: 1.38, modifier: .option)
        #expect(!e5 && !e6)
    }

    @Test("KnockDetector ignores Caps Lock alongside target modifier")
    func knockIgnoresCapsLock() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: [.command, .capsLock], timestamp: 2.00, modifier: .command)
        let e2 = send(&detector, flags: [.capsLock], timestamp: 2.06, modifier: .command)
        let e3 = send(&detector, flags: [.command, .capsLock], timestamp: 2.15, modifier: .command)
        let e4 = send(&detector, flags: [.capsLock], timestamp: 2.22, modifier: .command)
        #expect(!e1 && !e2 && !e3 && e4)
    }

    @Test("KnockDetector rejects too-slow double-tap")
    func knockRejectsSlowInterval() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .option, maxInterval: 0.35)
        let e2 = send(&detector, flags: [], timestamp: 1.05, modifier: .option, maxInterval: 0.35)
        let e3 = send(&detector, flags: .option, timestamp: 1.40, modifier: .option, maxInterval: 0.35)
        let e4 = send(&detector, flags: [], timestamp: 1.50, modifier: .option, maxInterval: 0.35)
        #expect(!e1 && !e2 && !e3 && !e4)
    }

    @Test("KnockDetector rejects held-key repeats")
    func knockRejectsHeldRepeats() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .control, timestamp: 1.00, modifier: .control)
        let e2 = send(&detector, flags: .control, timestamp: 1.05, modifier: .control)
        let e3 = send(&detector, flags: .control, timestamp: 1.10, modifier: .control)
        let e4 = send(&detector, flags: [], timestamp: 1.20, modifier: .control)
        #expect(!e1 && !e2 && !e3 && !e4)
    }

    @Test("KnockDetector rejects extra modifier chords and keyDown chords")
    func knockRejectsChords() {
        var detector = KnockDetector()
        // Extra modifier chord (Option + Shift)
        let a1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .option)
        let a2 = send(&detector, flags: [.option, .shift], timestamp: 1.05, modifier: .option)
        let a3 = send(&detector, flags: .option, timestamp: 1.10, modifier: .option)
        let a4 = send(&detector, flags: [], timestamp: 1.15, modifier: .option)
        // Follow-up single tap must still not trigger
        let a5 = send(&detector, flags: .option, timestamp: 1.20, modifier: .option)
        let a6 = send(&detector, flags: [], timestamp: 1.26, modifier: .option)
        #expect(!a1 && !a2 && !a3 && !a4 && !a5 && !a6)

        // keyDown chord (Option + key)
        detector.reset()
        let b1 = send(&detector, flags: .option, timestamp: 2.00, modifier: .option)
        let b2 = send(&detector, flags: .option, isKeyDown: true, timestamp: 2.05, modifier: .option)
        let b3 = send(&detector, flags: [], timestamp: 2.10, modifier: .option)
        let b4 = send(&detector, flags: .option, timestamp: 2.18, modifier: .option)
        let b5 = send(&detector, flags: [], timestamp: 2.24, modifier: .option)
        #expect(!b1 && !b2 && !b3 && !b4 && !b5)

        // keyDown between first release and second tap clears prior tap
        detector.reset()
        let c1 = send(&detector, flags: .shift, timestamp: 3.00, modifier: .shift)
        let c2 = send(&detector, flags: [], timestamp: 3.05, modifier: .shift)
        let c3 = send(&detector, flags: [], isKeyDown: true, timestamp: 3.12, modifier: .shift)
        let c4 = send(&detector, flags: .shift, timestamp: 3.18, modifier: .shift)
        let c5 = send(&detector, flags: [], timestamp: 3.24, modifier: .shift)
        #expect(!c1 && !c2 && !c3 && !c4 && !c5)
    }

    @Test("KnockDetector rejects .off modifier")
    func knockRejectsOffModifier() {
        var detector = KnockDetector()
        let e1 = send(&detector, flags: .option, timestamp: 1.00, modifier: .off)
        let e2 = send(&detector, flags: [], timestamp: 1.05, modifier: .off)
        let e3 = send(&detector, flags: .option, timestamp: 1.12, modifier: .off)
        let e4 = send(&detector, flags: [], timestamp: 1.18, modifier: .off)
        #expect(!e1 && !e2 && !e3 && !e4)
    }
}
