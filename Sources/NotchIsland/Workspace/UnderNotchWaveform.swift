import AppKit
import SwiftUI

/// Luminous liquid light-bars glowing directly along the bottom edge seam of the notch.
/// Uses a single-pass `Canvas` with 3 concentric vector strokes (zero `.blur()` / `CIFilter` / `.shadow(radius:)`).
public struct UnderNotchWaveformView: View {
    public static let barCount = 13
    public static let preferredHeight: CGFloat = 12
    public static let preferredSize = CGSize(width: 120, height: 12)

    public let bars: [CGFloat]
    public let accent: Color
    public let isPlaying: Bool
    public let phase: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(bars: [CGFloat], accent: Color, isPlaying: Bool, phase: Double) {
        self.bars = bars
        self.accent = accent
        self.isPlaying = isPlaying
        self.phase = phase
    }

    /// Interpolates 6 FFT/envelope bands symmetrically into `barCount` center-weighted edge light-bar lengths.
    public static func interpolatedHeights(
        bars: [CGFloat],
        isPlaying: Bool,
        phase: Double,
        maxHeight: CGFloat = 9.0,
        minHeight: CGFloat = 1.5
    ) -> [CGFloat] {
        let mid = CGFloat(barCount - 1) / 2.0
        let envelope: [CGFloat] = (0..<barCount).map { i in
            let norm = abs(CGFloat(i) - mid) / max(1, mid) // 0 at center, 1 at ends
            // Smooth raised-cosine taper so edge bars melt seamlessly into the hairline.
            return 0.14 + 0.86 * pow(cos(norm * .pi / 2), 1.35)
        }

        guard isPlaying else {
            return envelope.map { minHeight * (0.55 + 0.45 * $0) }
        }

        let safeBars: [CGFloat] = bars.count >= 2 ? bars : [0.35, 0.45, 0.65, 0.65, 0.45, 0.35]
        let maxIdx = safeBars.count - 1

        return (0..<barCount).map { i in
            let dist = abs(CGFloat(i) - mid) / max(1, mid) // 0 center, 1 edges
            let bandPos = (1.0 - dist) * CGFloat(maxIdx)
            let low = Int(floor(bandPos))
            let high = min(maxIdx, low + 1)
            let frac = bandPos - CGFloat(low)
            let rawBand = safeBars[low] + (safeBars[high] - safeBars[low]) * frac
            let clamped = min(1.0, max(0.0, rawBand))

            // Subtle traveling ripple along the notch seam keeps motion alive between FFT frames.
            let sway = CGFloat(0.11 * sin(phase * 2.2 * .pi + Double(i) * 0.65))
            let energy = min(1.0, max(0.08, clamped * 0.92 + 0.12 + sway))
            return minHeight + (maxHeight - minHeight) * envelope[i] * energy
        }
    }

    public var body: some View {
        let activeMotion = isPlaying && !reduceMotion
        let heights = Self.interpolatedHeights(
            bars: bars,
            isPlaying: activeMotion,
            phase: activeMotion ? phase : 0,
            maxHeight: 9.0,
            minHeight: 1.5
        )
        let baseY: CGFloat = 1.5
        let edgeColor = accent

        Canvas { context, size in
            guard size.width > 12 else { return }
            let inset: CGFloat = 6
            let startX = inset
            let endX = size.width - inset
            let span = max(1, endX - startX)
            let mid = CGFloat(Self.barCount - 1) / 2.0

            // 1. Subtle luminous baseline hairline along the bottom edge of the notch.
            var hairline = Path()
            hairline.move(to: CGPoint(x: startX, y: baseY))
            hairline.addLine(to: CGPoint(x: endX, y: baseY))

            let haloGradient = Gradient(stops: [
                .init(color: edgeColor.opacity(0.0), location: 0.0),
                .init(color: edgeColor.opacity(0.24), location: 0.22),
                .init(color: edgeColor.opacity(0.28), location: 0.5),
                .init(color: edgeColor.opacity(0.24), location: 0.78),
                .init(color: edgeColor.opacity(0.0), location: 1.0)
            ])
            let midGradient = Gradient(stops: [
                .init(color: edgeColor.opacity(0.0), location: 0.0),
                .init(color: edgeColor.opacity(0.55), location: 0.22),
                .init(color: edgeColor.opacity(0.62), location: 0.5),
                .init(color: edgeColor.opacity(0.55), location: 0.78),
                .init(color: edgeColor.opacity(0.0), location: 1.0)
            ])
            let coreGradient = Gradient(stops: [
                .init(color: Color.white.opacity(0.0), location: 0.0),
                .init(color: Color.white.opacity(0.82), location: 0.28),
                .init(color: Color.white.opacity(0.95), location: 0.5),
                .init(color: Color.white.opacity(0.82), location: 0.72),
                .init(color: Color.white.opacity(0.0), location: 1.0)
            ])

            let lineStart = CGPoint(x: startX, y: baseY)
            let lineEnd = CGPoint(x: endX, y: baseY)
            context.stroke(hairline, with: .linearGradient(haloGradient, startPoint: lineStart, endPoint: lineEnd),
                           style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            context.stroke(hairline, with: .linearGradient(midGradient, startPoint: lineStart, endPoint: lineEnd),
                           style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            context.stroke(hairline, with: .linearGradient(coreGradient, startPoint: lineStart, endPoint: lineEnd),
                           style: StrokeStyle(lineWidth: 0.9, lineCap: .round))

            // 2. Symmetric beat-reactive light bars radiating straight downward from the notch edge.
            let step = span / CGFloat(Self.barCount - 1)
            for i in 0..<Self.barCount {
                let x = startX + CGFloat(i) * step
                let drop = heights[i]
                let norm = abs(CGFloat(i) - mid) / max(1, mid)
                let fade = Double(max(0.22, 1.0 - norm * 0.72))

                var segment = Path()
                segment.move(to: CGPoint(x: x, y: baseY))
                segment.addLine(to: CGPoint(x: x, y: min(size.height - 1.0, baseY + drop)))

                context.stroke(segment, with: .color(edgeColor.opacity(0.24 * fade)),
                               style: StrokeStyle(lineWidth: 5.0, lineCap: .round))
                context.stroke(segment, with: .color(edgeColor.opacity(0.55 * fade)),
                               style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                context.stroke(segment, with: .color(Color.white.opacity(0.96 * fade)),
                               style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel("Now Playing Edge Light")
        .accessibilityHint("Click to open Dynamic Pill")
    }
}

private final class UnderNotchWaveformPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a single reusable borderless panel hugging the bottom edge seam of the notch.
/// Immediately orders out when hidden so steady-state CPU overhead stays at 0%.
@MainActor
public final class UnderNotchWaveformController {
    nonisolated(unsafe) private var panel: UnderNotchWaveformPanel?
    private var hostingView: NSHostingView<UnderNotchWaveformHostView>?
    private var state = UnderNotchWaveformState()
    private var onTapHandler: (@MainActor () -> Void)?

    public init() {}

    deinit {
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                existing.orderOut(nil)
            }
        } else {
            DispatchQueue.main.async {
                existing.orderOut(nil)
            }
        }
    }

    public func update(
        visible: Bool,
        display: DisplayInfo?,
        capsuleRect: CGRect?,
        bars: [CGFloat],
        accent: Color,
        isPlaying: Bool,
        onTap: @escaping @MainActor () -> Void
    ) {
        onTapHandler = onTap
        guard visible, let capsuleRect else {
            panel?.orderOut(nil)
            return
        }

        let width = max(84, capsuleRect.width - 18).rounded()
        let height = UnderNotchWaveformView.preferredHeight
        let rawX = (capsuleRect.midX - width / 2).rounded()
        let x: CGFloat
        if let display {
            let minX = display.frame.minX + 8
            let maxX = max(minX, display.frame.maxX - width - 8)
            x = min(max(rawX, minX), maxX)
        } else {
            x = rawX
        }
        // Straddle the bottom notch edge seam so light radiates seamlessly downward from the black cutout.
        let y = (capsuleRect.minY - 5).rounded()
        let frame = CGRect(x: x, y: y, width: width, height: height)

        state.bars = bars
        state.accent = accent
        state.isPlaying = isPlaying
        state.phase = ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: 1000)

        let targetPanel = ensurePanel(frame: frame)
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }
        if !targetPanel.isVisible {
            targetPanel.orderFrontRegardless()
        }
    }

    public func hide() {
        panel?.orderOut(nil)
    }

    private func ensurePanel(frame: CGRect) -> UnderNotchWaveformPanel {
        if let panel { return panel }
        let newPanel = UnderNotchWaveformPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.ignoresMouseEvents = false
        newPanel.isMovable = false
        newPanel.hidesOnDeactivate = false
        newPanel.isReleasedWhenClosed = false
        newPanel.level = .statusBar
        newPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let root = UnderNotchWaveformHostView(state: state) { [weak self] in
            self?.onTapHandler?()
        }
        let host = NSHostingView(rootView: root)
        newPanel.contentView = host
        self.hostingView = host
        self.panel = newPanel
        return newPanel
    }
}

@MainActor
private final class UnderNotchWaveformState: ObservableObject {
    @Published var bars: [CGFloat] = [0, 0, 0, 0, 0, 0]
    @Published var accent: Color = .cyan
    @Published var isPlaying = false
    @Published var phase: Double = 0
}

private struct UnderNotchWaveformHostView: View {
    @ObservedObject var state: UnderNotchWaveformState
    let onTap: () -> Void

    var body: some View {
        UnderNotchWaveformView(
            bars: state.bars,
            accent: state.accent,
            isPlaying: state.isPlaying,
            phase: state.phase
        )
        .onTapGesture(perform: onTap)
    }
}
