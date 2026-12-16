import Foundation

// Driven by monotonic time and actual pointer position. AppKit can miss an
// enter/exit when the status item moves or is hosted in the menu bar service.
struct PillHover {
    enum Action { case none, expand, present, retract, dismiss }
    private enum Phase { case idle, waiting, expanded, presented, suppressed }
    private var phase = Phase.idle
    private var entered = 0.0
    private var lastInside = 0.0
    private var previewDelay = 0.0

    mutating func suppressUntilExit() { phase = .suppressed }

    mutating func sample(at now: Double, inside: Bool, inPanel: Bool, held: Bool,
                         inlineTitle: Bool) -> Action {
        if inside { lastInside = now }
        switch phase {
        case .idle:
            guard inside && !held else { return .none }
            entered = now
            phase = .waiting
        case .waiting:
            guard inside && !held else { phase = .idle; return .none }
            if now - entered >= 0.09 {
                phase = .expanded
                previewDelay = inlineTitle ? 0.74 : 0.34
                return .expand
            }
        case .expanded:
            if !inside && now - lastInside > 0.085 {
                phase = .idle
                return .retract
            }
            if inside && !held && now - entered >= previewDelay {
                phase = .presented
                return .present
            }
        case .presented:
            if inPanel || held { lastInside = now }
            if now - lastInside >= 0.22 {
                phase = .idle
                return .dismiss
            }
        case .suppressed:
            if !inside && !held { phase = .idle }
        }
        return .none
    }
}
