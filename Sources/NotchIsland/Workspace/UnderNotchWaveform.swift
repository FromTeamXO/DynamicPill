import AppKit
import SwiftUI

/// Compact Apple Media Player–style 9-bar live beat waveform centered beneath the notch.
/// Zero blur/shadow shaders; pure capsule vector drawing for minimal CPU/GPU cost.
public struct UnderNotchWaveformView: View {
    public static let barCount = 9
    public static let preferredSize = CGSize(width: 78, height: 16)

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

    /// Interpolates 6 FFT/envelope bands smoothly into 9 symmetric center-weighted heights.
    public static func interpolatedHeights(
        bars: [CGFloat],
        isPlaying: Bool,
        phase: Double,
        maxHeight: CGFloat = 12.0,
        minHeight: CGFloat = 2.4
    ) -> [CGFloat] {
        // Tapered center-heavy envelope matching Apple's compact media visualizer silhouette.
        let envelope: [CGFloat] = [0.42, 0.64, 0.84, 0.96, 1.0, 0.96, 0.84, 0.64, 0.42]
        guard isPlaying else {
            return envelope.map { minHeight + ($0 * 0.9) }
        }

        let safeBars: [CGFloat] = bars.count >= 2 ? bars : [0.35, 0.45, 0.65, 0.65, 0.45, 0.35]
        let maxIdx = safeBars.count - 1
        let mid = CGFloat(barCount - 1) / 2.0

        return (0..<barCount).map { i in
            // Mirror symmetrically around the center bar so left/right sides feel balanced.
            let dist = abs(CGFloat(i) - mid) / mid // 0 at center, 1 at edges
            let bandPos = (1.0 - dist) * CGFloat(maxIdx)
            let low = Int(floor(bandPos))
            let high = min(maxIdx, low + 1)
            let frac = bandPos - CGFloat(low)
            let rawBand = safeBars[low] + (safeBars[high] - safeBars[low]) * frac
            let clamped = min(1.0, max(0.0, rawBand))

            // Gentle traveling sway keeps the bars fluid between FFT snapshots.
            let sway = CGFloat(0.10 * sin(phase * 2.0 * .pi + Double(i) * 0.72))
            let energy = min(1.0, max(0.08, clamped * 0.90 + 0.14 + sway))
            return minHeight + (maxHeight - minHeight) * envelope[i] * energy
        }
    }

    public var body: some View {
        let heights = Self.interpolatedHeights(
            bars: bars,
            isPlaying: isPlaying && !reduceMotion,
            phase: reduceMotion ? 0 : phase
        )
        let mid = CGFloat(Self.barCount - 1) / 2.0

        HStack(spacing: 3.4) {
            ForEach(0..<Self.barCount, id: \.self) { index in
                let dist = abs(CGFloat(index) - mid) / mid
                let barColor = index == 4 ? accent : (dist < 0.55 ? accent.opacity(0.88) : Color.white.opacity(0.82))
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.95), barColor],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 2.4, height: heights[index])
            }
        }
        .frame(width: Self.preferredSize.width, height: Self.preferredSize.height, alignment: .center)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.72))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                )
        )
        .contentShape(Capsule(style: .continuous))
        .accessibilityLabel("Now Playing Waveform")
        .accessibilityHint("Click to open Dynamic Pill")
    }
}

private final class UnderNotchWaveformPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a single reusable borderless panel holding the compact under-notch beat waveform.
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

        let size = UnderNotchWaveformView.preferredSize
        let rawX = (capsuleRect.midX - size.width / 2).rounded()
        let x: CGFloat
        if let display {
            let minX = display.frame.minX + 8
            let maxX = max(minX, display.frame.maxX - size.width - 8)
            x = min(max(rawX, minX), maxX)
        } else {
            x = rawX
        }
        let y = (capsuleRect.minY - size.height - 1).rounded()
        let frame = CGRect(x: x, y: y, width: size.width, height: size.height)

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
    @Published var accent: Color = .mint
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
