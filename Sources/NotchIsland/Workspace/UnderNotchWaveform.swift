import AppKit
import SwiftUI

/// Continuous album-cover-colored silk wave glowing flush along the bottom seam of the notch.
/// Single-pass `Canvas` with concentric vector strokes — zero `.blur()`, zero `CIFilter`, zero `.shadow(radius:)`.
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
            let bass = Double(min(1.0, max(0.08, (bars[0] + bars[1]) * 0.5)))
            let mid = Double(min(1.0, max(0.08, (bars[2] + bars[3]) * 0.5)))
            let treble = Double(min(1.0, max(0.08, (bars[4] + bars[5]) * 0.5)))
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

        TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 30.0 : nil, paused: !active)) { context in
            let t = active ? context.date.timeIntervalSinceReferenceDate : 0
            let energies = bandEnergies(time: t)

            Canvas { context, size in
                let w = size.width
                guard w > 16 else { return }
                let baseY: CGFloat = 3.8
                let maxAmp: CGFloat = min(10.5, max(4.0, size.height - baseY - 4.2))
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
                    let window = pow(sin(u * .pi), 2.15)

                    // Primary 3-band harmonic crest dipping cleanly downward from the curved seam.
                    let w1 = 0.55 * (0.5 + 0.5 * sin(u * 3.0 * .pi - t * 4.0)) * energies.bass
                    let w2 = 0.30 * (0.5 + 0.5 * sin(u * 5.6 * .pi + t * 5.4)) * energies.mid
                    let w3 = 0.15 * (0.5 + 0.5 * cos(u * 8.8 * .pi - t * 6.8)) * energies.treble
                    let crest = max(0.08, min(1.0, (w1 + w2 + w3) * 1.15 + 0.12))
                    let py = seamY + maxAmp * CGFloat(window * crest)

                    // Counter-flowing secondary harmonic shimmer.
                    let s1 = 0.55 * (0.5 + 0.5 * sin(u * 3.9 * .pi + t * 3.7)) * energies.mid
                    let s2 = 0.45 * (0.5 + 0.5 * cos(u * 7.2 * .pi - t * 5.8)) * energies.treble
                    let sCrest = max(0.06, min(0.88, (s1 + s2) * 1.02 + 0.08))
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

                let edgeGradient = Gradient(stops: [
                    .init(color: palette.primary.opacity(0.0), location: 0.0),
                    .init(color: palette.primary.opacity(0.18), location: 0.14),
                    .init(color: palette.primary.opacity(0.68), location: 0.30),
                    .init(color: palette.secondary.opacity(0.68), location: 0.70),
                    .init(color: palette.secondary.opacity(0.18), location: 0.86),
                    .init(color: palette.secondary.opacity(0.0), location: 1.0)
                ])
                let coreGradient = Gradient(stops: [
                    .init(color: Color.white.opacity(0.0), location: 0.0),
                    .init(color: Color.white.opacity(0.22), location: 0.16),
                    .init(color: Color.white.opacity(0.86), location: 0.32),
                    .init(color: Color.white.opacity(0.94), location: 0.50),
                    .init(color: Color.white.opacity(0.86), location: 0.68),
                    .init(color: Color.white.opacity(0.22), location: 0.84),
                    .init(color: Color.white.opacity(0.0), location: 1.0)
                ])

                // 1. Soft luminous liquid fill ribbon between curved seam and primary crest.
                context.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: palette.primary.opacity(0.22), location: 0.0),
                            .init(color: palette.secondary.opacity(0.09), location: 0.58),
                            .init(color: palette.secondary.opacity(0.0), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: w * 0.5, y: baseY),
                        endPoint: CGPoint(x: w * 0.5, y: baseY + maxAmp)
                    )
                )

                // 2. Counter-flowing secondary harmonic wave.
                let secondaryHaloGrad = Gradient(stops: [
                    .init(color: palette.secondary.opacity(0.0), location: 0.0),
                    .init(color: palette.secondary.opacity(0.08), location: 0.16),
                    .init(color: palette.secondary.opacity(0.26), location: 0.34),
                    .init(color: palette.primary.opacity(0.26), location: 0.66),
                    .init(color: palette.primary.opacity(0.08), location: 0.84),
                    .init(color: palette.primary.opacity(0.0), location: 1.0)
                ])
                context.stroke(
                    secondaryPath,
                    with: .linearGradient(secondaryHaloGrad, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    secondaryPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: palette.secondary.opacity(0.0), location: 0.0),
                            .init(color: palette.secondary.opacity(0.18), location: 0.16),
                            .init(color: palette.secondary.opacity(0.62), location: 0.34),
                            .init(color: Color.white.opacity(0.68), location: 0.50),
                            .init(color: palette.primary.opacity(0.62), location: 0.66),
                            .init(color: palette.primary.opacity(0.18), location: 0.84),
                            .init(color: palette.primary.opacity(0.0), location: 1.0)
                        ]),
                        startPoint: startPt,
                        endPoint: endPt
                    ),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                )

                // 3. Primary silk wave crest (4 concentric smooth luminous strokes).
                context.stroke(
                    primaryPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: palette.primary.opacity(0.0), location: 0.0),
                            .init(color: palette.primary.opacity(0.16), location: 0.30),
                            .init(color: palette.secondary.opacity(0.16), location: 0.70),
                            .init(color: palette.secondary.opacity(0.0), location: 1.0)
                        ]),
                        startPoint: startPt,
                        endPoint: endPt
                    ),
                    style: StrokeStyle(lineWidth: 7.2, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    primaryPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: palette.primary.opacity(0.0), location: 0.0),
                            .init(color: palette.primary.opacity(0.08), location: 0.14),
                            .init(color: palette.primary.opacity(0.32), location: 0.30),
                            .init(color: palette.secondary.opacity(0.32), location: 0.70),
                            .init(color: palette.secondary.opacity(0.08), location: 0.86),
                            .init(color: palette.secondary.opacity(0.0), location: 1.0)
                        ]),
                        startPoint: startPt,
                        endPoint: endPt
                    ),
                    style: StrokeStyle(lineWidth: 4.4, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    primaryPath,
                    with: .linearGradient(edgeGradient, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
                )
                context.stroke(
                    primaryPath,
                    with: .linearGradient(coreGradient, startPoint: startPt, endPoint: endPt),
                    style: StrokeStyle(lineWidth: 1.05, lineCap: .round, lineJoin: .round)
                )
            }
        }
        // Smoothstep horizontal fade mask ensures all strokes and fill dissolve seamlessly at both rounded corners.
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.00),
                    .init(color: .clear, location: 0.05),
                    .init(color: .black.opacity(0.14), location: 0.12),
                    .init(color: .black.opacity(0.48), location: 0.20),
                    .init(color: .black.opacity(0.84), location: 0.29),
                    .init(color: .black, location: 0.39),
                    .init(color: .black, location: 0.61),
                    .init(color: .black.opacity(0.84), location: 0.71),
                    .init(color: .black.opacity(0.48), location: 0.80),
                    .init(color: .black.opacity(0.14), location: 0.88),
                    .init(color: .clear, location: 0.95),
                    .init(color: .clear, location: 1.00)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityLabel("Now Playing Silk Wave")
        .accessibilityHint("Click to open Dynamic Pill")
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
            panel?.orderOut(nil)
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
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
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
