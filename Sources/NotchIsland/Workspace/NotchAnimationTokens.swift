import Foundation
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
    public static let closedToPeek: Animation = .spring(response: 0.34, dampingFraction: 0.78, blendDuration: 0.12)
    public static let peekToExpanded: Animation = .spring(response: 0.44, dampingFraction: 0.76, blendDuration: 0.15)
    public static let collapse: Animation = .spring(response: 0.48, dampingFraction: 0.80, blendDuration: 0.12)
    public static let hoverBounce: Animation = .spring(response: 0.28, dampingFraction: 0.70, blendDuration: 0.08)
    public static let hudTransition: Animation = .spring(response: 0.30, dampingFraction: 0.82, blendDuration: 0.10)

    /// Returns `nil` when Reduce Motion is enabled so SwiftUI performs instant state swaps.
    public static func animation(_ base: Animation, reducedMotion: Bool) -> Animation? {
        reducedMotion ? nil : base
    }
}
