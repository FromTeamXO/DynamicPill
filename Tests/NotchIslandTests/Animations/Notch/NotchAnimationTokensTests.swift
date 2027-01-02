import Foundation
import Testing
@testable import NotchIsland

@Suite("NotchAnimationTokens")
@MainActor
struct NotchAnimationTokensTests {
    @Test("NotchStateMachine transitions and duplicate-transition return values")
    func notchStateMachineTransitions() {
        var machine = NotchStateMachine()
        #expect(machine.phase == .closed)
        #expect(machine.reason == nil)
        #expect(!machine.isExpanded)
        #expect(!machine.isPeeking)

        // Closing while already closed is a no-op
        let closeWhenClosed = machine.close()
        #expect(closeWhenClosed == false)

        // closed -> peeking
        let peekFromClosed = machine.peek(reason: .hover)
        #expect(peekFromClosed == true)
        #expect(machine.phase == .peeking)
        #expect(machine.reason == .hover)
        #expect(machine.isPeeking)
        #expect(!machine.isExpanded)

        // Duplicate peek does not transition
        let duplicatePeek = machine.peek(reason: .notification)
        #expect(duplicatePeek == false)
        #expect(machine.phase == .peeking)
        #expect(machine.reason == .hover)

        // peeking -> expanded
        let openFromPeek = machine.open(reason: .click)
        #expect(openFromPeek == true)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .click)
        #expect(machine.isExpanded)
        #expect(!machine.isPeeking)

        // Peeking while expanded never demotes
        let peekWhenExpanded = machine.peek(reason: .hover)
        #expect(peekWhenExpanded == false)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .click)

        // Opening while already expanded returns false but updates reason
        let openWhenExpanded = machine.open(reason: .knock)
        #expect(openWhenExpanded == false)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .knock)

        // expanded -> closed
        let closeFromExpanded = machine.close()
        #expect(closeFromExpanded == true)
        #expect(machine.phase == .closed)
        #expect(machine.reason == nil)

        // Direct closed -> expanded
        let openFromClosed = machine.open(reason: .shortcut)
        #expect(openFromClosed == true)
        #expect(machine.phase == .expanded)
        #expect(machine.reason == .shortcut)
        let closeAgain = machine.close()
        #expect(closeAgain == true)

        // Init with closed ignores non-nil reason
        let sanitized = NotchStateMachine(phase: .closed, reason: .drag)
        #expect(sanitized.reason == nil)
    }


    @Test("NotchAnimationTokens respects Reduce Motion")
    func notchAnimationTokensReduceMotion() {
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.closedToPeek, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.peekToExpanded, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.collapse, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hoverBounce, reducedMotion: true) == nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hudTransition, reducedMotion: true) == nil)

        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.closedToPeek, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.peekToExpanded, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.collapse, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hoverBounce, reducedMotion: false) != nil)
        #expect(NotchAnimationTokens.animation(NotchAnimationTokens.hudTransition, reducedMotion: false) != nil)
    }
}
