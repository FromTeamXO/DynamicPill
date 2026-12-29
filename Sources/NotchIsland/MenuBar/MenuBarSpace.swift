import AppKit
import SwiftUI

struct MenuBarSpace: Equatable {
    let available: CGFloat
    let displaced: Bool

    init(frame: CGRect, screen: CGRect, rightArea: CGRect?) {
        // The leading edge moves during our own animation. Only use the
        // trailing edge, which moves when the items to our right change.
        let boundary = rightArea?.minX ?? screen.midX
        let inRow = frame.height > 0 && abs(frame.maxY - screen.maxY) <= 2
            && frame.maxX > boundary && frame.maxX <= screen.maxX + 1
        displaced = !inRow
        // Allow for AppKit's two 8pt margins and a small gap at the cutout.
        available = inRow ? max(24, floor(frame.maxX - boundary - 24)) : 48
    }

    var budget: CGFloat { min(204, available) }

    func prefersCompactBattery(currentlyCompact: Bool) -> Bool {
        // Allow for 100%, the gauge and both capsule insets.
        displaced || available < (currentlyCompact ? 108 : 90)
    }

    func prefersIcons(currentlyCompact: Bool) -> Bool {
        // Leave enough space for another status item before the current
        // one reaches the cutout. Don't oscillate at the threshold.
        displaced || available < (currentlyCompact ? 248 : 208)
    }
}

// Fade the two sets of glyphs inside one continuously sized capsule.
// Measuring with an unspecified proposal keeps text at its natural width.
struct PillWidthTransition: Layout {
    let progress: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count >= 2 else {
            return subviews.first?.sizeThatFits(.unspecified) ?? .zero
        }
        let regular = subviews[0].sizeThatFits(.unspecified)
        let compact = subviews[1].sizeThatFits(.unspecified)
        return CGSize(width: regular.width + (compact.width - regular.width) * progress,
                      height: max(regular.height, compact.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count >= 2 else {
            subviews.first?.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
            return
        }
        for view in subviews {
            view.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
        }
    }
}
