import Foundation
import QuartzCore
import SwiftUI

public enum NotchPhase: Equatable, Sendable {
    case closed
    case peeking
    case expanded
}

public enum NotchOpenReason: Equatable, Sendable {
    case hover
    case click
    case drag
    case knock
    case shortcut
    case notification
}

/// Deterministic, side-effect-free state machine for notch / floating capsule presentation.
public struct NotchStateMachine: Equatable, Sendable {
    public private(set) var phase: NotchPhase = .closed
    public private(set) var reason: NotchOpenReason?

    public var isExpanded: Bool { phase == .expanded }
    public var isPeeking: Bool { phase == .peeking }

    public init(phase: NotchPhase = .closed, reason: NotchOpenReason? = nil) {
        self.phase = phase
        self.reason = phase == .closed ? nil : reason
    }

    /// Transitions into `.peeking` unless already `.expanded` (never demotes an open panel).
    @discardableResult
    public mutating func peek(reason: NotchOpenReason) -> Bool {
        guard phase == .closed else { return false }
        phase = .peeking
        self.reason = reason
        return true
    }

    /// Transitions into `.expanded` from either `.closed` or `.peeking`.
    /// If already expanded, updates `reason` only when different and returns `false`.
    @discardableResult
    public mutating func open(reason: NotchOpenReason) -> Bool {
        let changed = phase != .expanded
        phase = .expanded
        self.reason = reason
        return changed
    }

    /// Collapses back to `.closed` and clears `reason`.
    @discardableResult
    public mutating func close() -> Bool {
        guard phase != .closed || reason != nil else { return false }
        phase = .closed
        reason = nil
        return true
    }
}

/// Clean-room spring tokens tuned for notch expansion, hover feedback, and HUD transitions.
public enum NotchAnimationTokens {
    public static let closedToPeek: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24)
    public static let peekToExpanded: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.28)
    public static let collapse: Animation = .timingCurve(0.32, 0.0, 0.67, 0.0, duration: 0.16)
    public static let hoverBounce: Animation = .spring(response: 0.24, dampingFraction: 0.78, blendDuration: 0.06)
    public static let hudTransition: Animation = .spring(response: 0.28, dampingFraction: 0.84, blendDuration: 0.08)

    /// Unified timing shared between AppKit `panel.setFrame` and SwiftUI transitions
    /// so the glass frame and inner content always morph as one fluid surface.
    public static let liquidMorphDuration: TimeInterval = 0.28
    public static var liquidMorphTiming: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
    }
    public static let liquidMorph: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: liquidMorphDuration)
    public static let peekOpenDuration: TimeInterval = 0.24
    public static var peekOpenTiming: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
    }
    public static let peekCollapseDuration: TimeInterval = 0.16
    public static var peekCollapseTiming: CAMediaTimingFunction {
        CAMediaTimingFunction(controlPoints: 0.32, 0.0, 0.67, 0.0)
    }

    /// Returns `nil` when Reduce Motion is enabled so SwiftUI performs instant state swaps.
    public static func animation(_ base: Animation, reducedMotion: Bool) -> Animation? {
        reducedMotion ? nil : base
    }
}
