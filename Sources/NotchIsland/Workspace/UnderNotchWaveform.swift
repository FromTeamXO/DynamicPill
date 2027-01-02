import AppKit
import SwiftUI

/// Continuous album-cover-colored silk wave glowing flush along the bottom seam of the notch.
/// Single-pass synchronous `Canvas` with direct smoothstep-feathered vector strokes —
/// zero `.mask`, zero `.blur()`, zero `CIFilter`, zero `.shadow(radius:)`.
public struct UnderNotchWaveformView: View {
    public static let barCount = 13
    public static let preferredHeight: CGFloat = 20
    public static let preferredSize = CGSize(width: 140, height: 20)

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

    /// Interpolates 6 FFT/envelope bands symmetrically into `barCount` center-weighted heights.
    /// Kept for unit-test and caller compatibility.
    public static func interpolatedHeights(
        bars: [CGFloat],
        isPlaying: Bool,
        phase: Double,
        maxHeight: CGFloat = 11.5,
        minHeight: CGFloat = 2.2
    ) -> [CGFloat] {
        let mid = CGFloat(barCount - 1) / 2.0
        let envelope: [CGFloat] = (0..<barCount).map { i in
            let norm = abs(CGFloat(i) - mid) / max(1, mid)
            return 0.14 + 0.86 * pow(cos(norm * .pi / 2), 1.35)
        }
        guard isPlaying else {
            return envelope.map { minHeight * (0.55 + 0.45 * $0) }
        }
        let hasSignal = (bars.max() ?? 0) >= 0.08 && bars.count >= 2
        if !hasSignal {
            return (0..<barCount).map { i in
                let dist = abs(CGFloat(i) - mid) / max(1, mid)
                let wave1 = sin(phase * 3.8 + Double(i) * 0.78)
                let wave2 = cos(phase * 6.1 - Double(dist) * 3.4)
                let wave3 = sin(phase * 2.3 + Double(i) * 0.35)
                let combined = 0.5 + 0.24 * wave1 + 0.16 * wave2 + 0.10 * wave3
                let energy = CGFloat(min(0.95, max(0.25, combined)))
                return minHeight + (maxHeight - minHeight) * envelope[i] * energy
            }
        }
        let maxIdx = bars.count - 1
        return (0..<barCount).map { i in
            let dist = abs(CGFloat(i) - mid) / max(1, mid)
            let bandPos = (1.0 - dist) * CGFloat(maxIdx)
            let low = Int(floor(bandPos))
            let high = min(maxIdx, low + 1)
            let frac = bandPos - CGFloat(low)
            let rawBand = bars[low] + (bars[high] - bars[low]) * frac
            let clamped = min(1.0, max(0.0, rawBand))
            let sway = CGFloat(0.11 * sin(phase * 2.2 * .pi + Double(i) * 0.65))
            let energy = min(1.0, max(0.16, clamped * 0.92 + 0.14 + sway))
            return minHeight + (maxHeight - minHeight) * envelope[i] * energy
        }
    }

    private static func dualTonePalette(from raw: Color) -> (primary: Color, secondary: Color) {
        let fallbackHue: CGFloat = 0.52 // Vibrant aqua fallback
        var hue: CGFloat = fallbackHue
        var sat: CGFloat = 0.85
        var bri: CGFloat = 0.95
        if let rgb = NSColor(raw).usingColorSpace(.sRGB) {
            var h: CGFloat = 0
            var s: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            if s > 0.08 && b > 0.08 {
                hue = h
                sat = s
                bri = b
            }
        }
        let primarySat = max(0.68, sat)
        let primaryBri = max(0.88, bri)
        let primary = Color(hue: Double(hue), saturation: Double(primarySat), brightness: Double(primaryBri))
        let secondaryHue = (Double(hue) + 0.11).truncatingRemainder(dividingBy: 1.0)
        let secondary = Color(hue: secondaryHue, saturation: Double(min(1.0, primarySat * 0.95)), brightness: 1.0)
        return (primary, secondary)
    }

    private func bandEnergies(time t: Double) -> (bass: Double, mid: Double, treble: Double) {
        guard isPlaying, !reduceMotion else {
            return (0.12, 0.10, 0.08)
        }
        let hasSignal = (bars.max() ?? 0) >= 0.08 && bars.count >= 6
        if hasSignal {
            let bass = Double(min(1.0, max(0.22, (bars[0] + bars[1]) * 0.5)))
            let mid = Double(min(1.0, max(0.20, (bars[2] + bars[3]) * 0.5)))
            let treble = Double(min(1.0, max(0.18, (bars[4] + bars[5]) * 0.5)))
            return (bass, mid, treble)
        }
        // Smooth organic fallback motion when live FFT isn't supplying values.
        let bass = 0.48 + 0.28 * sin(t * 2.9) + 0.12 * cos(t * 5.2)
        let mid = 0.44 + 0.26 * sin(t * 3.8 + 1.1) + 0.10 * sin(t * 6.4)
        let treble = 0.36 + 0.22 * cos(t * 5.1 + 0.6)
        return (min(1, max(0.15, bass)), min(1, max(0.15, mid)), min(1, max(0.15, treble)))
    }

    public var body: some View {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let active = isPlaying && !reduceMotion
        let palette = Self.dualTonePalette(from: accent)

        // Cap at 60 fps (30 fps in Low Power Mode) to avoid unnecessary compositor pressure inside a transparent NSPanel.
        TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 30.0 : 1.0 / 60.0, paused: !active)) { context in
            let t = active ? context.date.timeIntervalSinceReferenceDate : 0
            let energies = bandEnergies(time: t)

            Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false) { context, size in
                let w = size.width
                guard w > 16 else { return }
                let baseY: CGFloat = 3.8
                let maxAmp: CGFloat = min(10.8, max(4.0, size.height - baseY - 4.0))
                let samples = max(48, Int(w / 1.8))

                var topPoints: [CGPoint] = []
                var primaryPoints: [CGPoint] = []
                var secondaryPoints: [CGPoint] = []
                topPoints.reserveCapacity(samples + 1)
                primaryPoints.reserveCapacity(samples + 1)
                secondaryPoints.reserveCapacity(samples + 1)

                for step in 0...samples {
                    let u = Double(step) / Double(samples)
                    let x = CGFloat(u) * w

                    // Gently curve the outer 22% upward so the ribbon wraps smoothly around the notch's rounded corners.
                    let edgeDist = min(u, 1.0 - u)
                    let cornerT = max(0.0, 1.0 - edgeDist / 0.22)
                    let cornerLift = 2.6 * CGFloat(pow(cornerT, 2.2))
                    let seamY = baseY - cornerLift

                    // Broad, silky bell envelope pins amplitude smoothly to zero before the corners.
                    let window = pow(sin(u * .pi), 1.85)

                    // Primary 3-band harmonic crest dipping cleanly downward from the curved seam.
                    let w1 = 0.55 * (0.5 + 0.5 * sin(u * 3.0 * .pi - t * 4.0)) * energies.bass
                    let w2 = 0.30 * (0.5 + 0.5 * sin(u * 5.6 * .pi + t * 5.4)) * energies.mid
                    let w3 = 0.15 * (0.5 + 0.5 * cos(u * 8.8 * .pi - t * 6.8)) * energies.treble
                    let crest = max(0.20, min(1.0, (w1 + w2 + w3) * 1.15 + 0.16))
                    let py = seamY + maxAmp * CGFloat(window * crest)

                    // Counter-flowing secondary harmonic shimmer.
                    let s1 = 0.55 * (0.5 + 0.5 * sin(u * 3.9 * .pi + t * 3.7)) * energies.mid
                    let s2 = 0.45 * (0.5 + 0.5 * cos(u * 7.2 * .pi - t * 5.8)) * energies.treble
                    let sCrest = max(0.14, min(0.88, (s1 + s2) * 1.02 + 0.12))
                    let sy = seamY + maxAmp * 0.76 * CGFloat(window * sCrest)

                    topPoints.append(CGPoint(x: x, y: seamY))
                    primaryPoints.append(CGPoint(x: x, y: py))
                    secondaryPoints.append(CGPoint(x: x, y: sy))
                }

                let primaryPath = Self.smoothPath(through: primaryPoints)
                let secondaryPath = Self.smoothPath(through: secondaryPoints)

                var fillPath = Self.smoothPath(through: primaryPoints)
                for pt in topPoints.reversed() {
                    fillPath.addLine(to: pt)
                }
                fillPath.closeSubpath()

                let startPt = CGPoint(x: 0, y: baseY)
                let endPt = CGPoint(x: w, y: baseY)

                // Direct smoothstep-feathered horizontal gradients avoid SwiftUI `.mask` compositor dropouts
                // inside transparent borderless NSPanels while dissolving cleanly to 0 alpha on both outer 5% margins.
                let fillGradient = Self.featheredGradient(
                    left: palette.primary,
                    right: palette.secondary,
                    peakAlpha: 0.22
                )
                let secondaryHaloGrad = Self.featheredGradient(
                    left: palette.secondary,
                    right: palette.primary,
                    peakAlpha: 0.30
                )
                let secondaryCoreGrad = Self.featheredGradient(
                    left: palette.secondary,
                    right: palette.primary,
                    center: .white,
                    peakAlpha: 0.68,
                    centerAlpha: 0.74
                )
                let outerHaloGrad = Self.featheredGradient(
                    left: palette.primary,
                    right: palette.secondary,
                    peakAlpha: 0.24
                )
                let midHaloGrad = Self.featheredGradient(
                    left: palette.primary,
                    right: palette.secondary,
                    peakAlpha: 0.42
                )
                let edgeGradient = Self.featheredGradient(
                    left: palette.primary,
                    right: palette.secondary,
                    peakAlpha: 0.84
                )
                let coreGradient = Self.featheredGradient(
                    left: .white,
                    right: .white,
                    center: .white,
                    peakAlpha: 0.90,
                    centerAlpha: 0.98
                )

                // 1. Soft luminous liquid fill ribbon between curved seam and primary crest.
                context.fill(
                    fillPath,
                    with: .linearGradient(fillGradient, startPoint: startPt, endPoint: endPt)
                )

                // 2. Counter-flowing secondary harmonic wave.
                context.stroke(
                    secondaryPath,
                    with: .linearGradient(secondaryHaloGrad, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    secondaryPath,
                    with: .linearGradient(secondaryCoreGrad, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 1.55, lineCap: .round, lineJoin: .round)
                )

                // 3. Primary silk wave crest (4 concentric smooth luminous strokes).
                context.stroke(
                    primaryPath,
                    with: .linearGradient(outerHaloGrad, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 7.0, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    primaryPath,
                    with: .linearGradient(midHaloGrad, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    primaryPath,
                    with: .linearGradient(edgeGradient, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    primaryPath,
                    with: .linearGradient(coreGradient, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel("Now Playing Silk Wave")
        .accessibilityHint("Click to open Dynamic Pill")
    }

    private static func smoothstepAlpha(at u: Double) -> Double {
        let edgeDist = min(u, 1.0 - u)
        let start = 0.05
        let end = 0.30
        if edgeDist <= start { return 0.0 }
        if edgeDist >= end { return 1.0 }
        let x = (edgeDist - start) / (end - start)
        return x * x * (3.0 - 2.0 * x)
    }

    private static func featheredGradient(
        left: Color,
        right: Color,
        center: Color? = nil,
        peakAlpha: Double,
        centerAlpha: Double? = nil
    ) -> Gradient {
        let basePositions: [Double] = [0.00, 0.05, 0.10, 0.15, 0.20, 0.25, 0.30, 0.70, 0.75, 0.80, 0.85, 0.90, 0.95, 1.00]
        var stops: [Gradient.Stop] = basePositions.map { u in
            let color = u <= 0.5 ? left : right
            return .init(color: color.opacity(peakAlpha * smoothstepAlpha(at: u)), location: u)
        }
        if let center {
            stops.append(.init(color: center.opacity(centerAlpha ?? peakAlpha), location: 0.50))
            stops.sort { $0.location < $1.location }
        }
        return Gradient(stops: stops)
    }

    private static func smoothPath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            for pt in points.dropFirst() { path.addLine(to: pt) }
            return path
        }
        for i in 1..<(points.count - 1) {
            let current = points[i]
            let next = points[i + 1]
            let midpoint = CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5)
            path.addQuadCurve(to: midpoint, control: current)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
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
            hide()
            return
        }

        let width = max(120, capsuleRect.width - 2).rounded()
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
        // Centerline sits 1.8pt below the notch bottom edge while rounded ends curve gently up and fade out.
        let y = (capsuleRect.minY - 18).rounded()
        let frame = CGRect(x: x, y: y, width: width, height: height)

        // Only publish meaningful state changes; `TimelineView` owns continuous phase animation,
        // so churning `state.phase` at 30 Hz needlessly rebuilt the entire hosting view subtree.
        if !Self.barsApproximatelyEqual(state.bars, bars) {
            state.bars = bars
        }
        if state.accent != accent {
            state.accent = accent
        }
        if state.isPlaying != isPlaying {
            state.isPlaying = isPlaying
        }

        let targetPanel = ensurePanel(frame: frame)
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }
        if !targetPanel.isVisible {
            targetPanel.orderFrontRegardless()
        }
    }

    public func hide() {
        if state.isPlaying {
            state.isPlaying = false
        }
        panel?.orderOut(nil)
    }

    private static func barsApproximatelyEqual(_ lhs: [CGFloat], _ rhs: [CGFloat]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) where abs(a - b) > 0.008 {
            return false
        }
        return true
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
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        newPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let root = UnderNotchWaveformHostView(state: state) { [weak self] in
            self?.onTapHandler?()
        }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.wantsLayer = true
        host.frame = CGRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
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
