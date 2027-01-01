import AppKit
import SwiftUI

public struct LiquidGlowTheme: Equatable, Sendable {
    public let primary: Color
    public let secondary: Color
    public let core: Color
    public let musicAccent: Color?
    public let audioEnergy: CGFloat

    public init(
        primary: Color,
        secondary: Color,
        core: Color,
        musicAccent: Color? = nil,
        audioEnergy: CGFloat = 0
    ) {
        self.primary = primary
        self.secondary = secondary
        self.core = core
        self.musicAccent = musicAccent
        self.audioEnergy = audioEnergy
    }

    public static func aqua(musicAccent: Color? = nil, audioEnergy: CGFloat = 0) -> LiquidGlowTheme {
        LiquidGlowTheme(
            primary: Color(red: 0.22, green: 0.88, blue: 1.0),
            secondary: musicAccent ?? Color(red: 0.14, green: 0.56, blue: 1.0),
            core: Color(red: 0.92, green: 0.99, blue: 1.0),
            musicAccent: musicAccent,
            audioEnergy: audioEnergy
        )
    }

    public static func iceWhite(musicAccent: Color? = nil, audioEnergy: CGFloat = 0) -> LiquidGlowTheme {
        LiquidGlowTheme(
            primary: Color(white: 0.92),
            secondary: musicAccent ?? Color(red: 0.78, green: 0.88, blue: 1.0),
            core: .white,
            musicAccent: musicAccent,
            audioEnergy: audioEnergy
        )
    }

    public static func forStyle(
        _ style: LiquidGlowStyle,
        musicAccent: Color? = nil,
        audioEnergy: CGFloat = 0
    ) -> LiquidGlowTheme? {
        switch style {
        case .aqua:
            return .aqua(musicAccent: musicAccent, audioEnergy: audioEnergy)
        case .iceWhite:
            return .iceWhite(musicAccent: musicAccent, audioEnergy: audioEnergy)
        case .off:
            return nil
        }
    }
}

public struct LiquidNotchRevealView: View {
    public let capsuleSize: CGSize
    public let cornerRadius: CGFloat
    public let margin: CGFloat
    public let startTime: Date
    public let theme: LiquidGlowTheme
    public let isAnimating: Bool
    public let reducedMotion: Bool

    public init(
        capsuleSize: CGSize,
        cornerRadius: CGFloat,
        margin: CGFloat,
        startTime: Date,
        theme: LiquidGlowTheme,
        isAnimating: Bool,
        reducedMotion: Bool = false
    ) {
        self.capsuleSize = capsuleSize
        self.cornerRadius = cornerRadius
        self.margin = margin
        self.startTime = startTime
        self.theme = theme
        self.isAnimating = isAnimating
        self.reducedMotion = reducedMotion
    }

    public var body: some View {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        TimelineView(.animation(minimumInterval: lowPower ? (1.0 / 30.0) : nil, paused: !isAnimating || reducedMotion)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startTime)
            let frame = LiquidRevealPhysics.evaluate(
                elapsed: elapsed,
                width: capsuleSize.width,
                height: capsuleSize.height,
                cornerRadius: cornerRadius,
                reducedMotion: reducedMotion
            )

            Canvas { context, _ in
                guard !frame.isFinished else { return }
                let u = frame.scaleFactor
                let origin = CGPoint(x: margin, y: 0)
                let w = capsuleSize.width
                let h = capsuleSize.height
                let r = LiquidRevealPhysics.clampedCornerRadius(height: h, cornerRadius: cornerRadius)

                if frame.flowOpacity > 0.005 && frame.flowProgress > 0.005 {
                    let leftPath = halfContourPath(origin: origin, width: w, height: h, cornerRadius: r, rightSide: false)
                        .trimmedPath(from: 0, to: frame.flowProgress)
                    let rightPath = halfContourPath(origin: origin, width: w, height: h, cornerRadius: r, rightSide: true)
                        .trimmedPath(from: 0, to: frame.flowProgress)

                    let energyBoost = 1.0 + Double(min(max(theme.audioEnergy, 0), 1)) * 0.25
                    let baseAlpha = Double(frame.flowOpacity)

                    // 3 concentric vector strokes: zero blur/CIFilter/shadow overhead.
                    let layers: [(CGFloat, Double, Color)] = [
                        (6.0 * u, 0.14 * baseAlpha * energyBoost, theme.secondary),
                        (3.0 * u, 0.36 * baseAlpha * energyBoost, theme.primary),
                        (1.2 * u, 0.95 * baseAlpha, theme.core)
                    ]
                    for (strokeWidth, opacity, color) in layers {
                        let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
                        context.stroke(leftPath, with: .color(color.opacity(min(1, opacity))), style: style)
                        context.stroke(rightPath, with: .color(color.opacity(min(1, opacity))), style: style)
                    }
                }

                if frame.dropActive && frame.dropOpacity > 0.01 {
                    let cx = origin.x + frame.dropCenterX
                    let cy = origin.y + frame.dropCenterY
                    let rx = frame.dropRadiusX
                    let ry = frame.dropRadiusY
                    let alpha = Double(frame.dropOpacity)

                    if frame.neckWidth > 0.2 {
                        var neck = Path()
                        let topY = origin.y + h - 0.5
                        let halfNeck = frame.neckWidth * 0.5
                        neck.move(to: CGPoint(x: cx - halfNeck * 1.35, y: topY))
                        neck.addQuadCurve(
                            to: CGPoint(x: cx - rx * 0.45, y: cy - ry * 0.55),
                            control: CGPoint(x: cx - halfNeck * 0.4, y: (topY + cy) * 0.5)
                        )
                        neck.addLine(to: CGPoint(x: cx + rx * 0.45, y: cy - ry * 0.55))
                        neck.addQuadCurve(
                            to: CGPoint(x: cx + halfNeck * 1.35, y: topY),
                            control: CGPoint(x: cx + halfNeck * 0.4, y: (topY + cy) * 0.5)
                        )
                        neck.closeSubpath()
                        context.fill(neck, with: .color(theme.primary.opacity(0.75 * alpha)))
                    }

                    let dropRect = CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2)
                    let dropPath = Path(ellipseIn: dropRect)
                    context.fill(dropPath, with: .color(theme.secondary.opacity(0.28 * alpha)))
                    context.fill(dropPath, with: .color(theme.primary.opacity(0.88 * alpha)))

                    // Upper-left specular highlight dot.
                    let specR = max(0.8, rx * 0.28)
                    let specRect = CGRect(
                        x: cx - rx * 0.36 - specR,
                        y: cy - ry * 0.36 - specR,
                        width: specR * 2,
                        height: specR * 2
                    )
                    context.fill(Path(ellipseIn: specRect), with: .color(theme.core.opacity(0.92 * alpha)))
                }

                if frame.rippleActive && frame.rippleOpacity > 0.01 {
                    let cx = origin.x + w * 0.5
                    let cy = origin.y + h + 10.0 * u
                    let r = frame.rippleRadius
                    let ringRect = CGRect(x: cx - r, y: cy - r * 0.42, width: r * 2, height: r * 0.84)
                    let ring = Path(ellipseIn: ringRect)
                    let alpha = Double(frame.rippleOpacity)
                    context.stroke(
                        ring,
                        with: .color(theme.secondary.opacity(0.22 * alpha)),
                        lineWidth: 3.0 * u
                    )
                    context.stroke(
                        ring,
                        with: .color(theme.primary.opacity(0.78 * alpha)),
                        lineWidth: 1.2 * u
                    )
                }

                for drop in frame.microDroplets where drop.opacity > 0.01 {
                    let dx = origin.x + drop.x
                    let dy = origin.y + drop.y
                    let dr = drop.radius
                    let rect = CGRect(x: dx - dr, y: dy - dr, width: dr * 2, height: dr * 2)
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(theme.primary.opacity(Double(drop.opacity) * 0.9))
                    )
                    context.fill(
                        Path(ellipseIn: rect.insetBy(dx: dr * 0.28, dy: dr * 0.28)),
                        with: .color(theme.core.opacity(Double(drop.opacity) * 0.85))
                    )
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func halfContourPath(
        origin: CGPoint,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        rightSide: Bool
    ) -> Path {
        var path = Path()
        let xEdge = rightSide ? origin.x + width : origin.x
        let yTop = origin.y
        let yBottom = origin.y + height
        let midX = origin.x + width * 0.5

        path.move(to: CGPoint(x: xEdge, y: yTop))
        path.addLine(to: CGPoint(x: xEdge, y: yBottom - cornerRadius))

        if cornerRadius > 0 {
            let center = CGPoint(
                x: rightSide ? xEdge - cornerRadius : xEdge + cornerRadius,
                y: yBottom - cornerRadius
            )
            let startAngle: Angle = rightSide ? .degrees(0) : .degrees(180)
            let endAngle: Angle = .degrees(90)
            path.addArc(
                center: center,
                radius: cornerRadius,
                startAngle: startAngle,
                endAngle: endAngle,
                clockwise: !rightSide
            )
        }

        path.addLine(to: CGPoint(x: midX, y: yBottom))
        return path
    }
}

private final class LiquidSplashPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
public final class LiquidSplashOverlayController {
    private var panel: LiquidSplashPanel?
    private var dismissTask: Task<Void, Never>?

    public init() {}

    deinit {
        dismissTask?.cancel()
    }

    public func play(
        on screen: NSScreen,
        capsuleRect: CGRect,
        cornerRadius: CGFloat,
        theme: LiquidGlowTheme,
        reducedMotion: Bool
    ) {
        cancel()
        guard !reducedMotion else { return }

        let u = LiquidRevealPhysics.scaleFactor(for: capsuleRect.height)
        let margin = 44.0 * u
        let dropRoom = 48.0 * u
        let panelFrame = CGRect(
            x: (capsuleRect.minX - margin).rounded(),
            y: (capsuleRect.minY - dropRoom).rounded(),
            width: (capsuleRect.width + margin * 2).rounded(),
            height: (capsuleRect.height + dropRoom).rounded()
        )
        // Clamp vertically inside the screen frame top edge.
        let clampedTop = min(panelFrame.maxY, screen.frame.maxY)
        let finalFrame = CGRect(
            x: panelFrame.minX,
            y: clampedTop - panelFrame.height,
            width: panelFrame.width,
            height: panelFrame.height
        )

        let overlay = ensurePanel()
        let start = Date()
        let view = LiquidNotchRevealView(
            capsuleSize: capsuleRect.size,
            cornerRadius: cornerRadius,
            margin: margin,
            startTime: start,
            theme: theme,
            isAnimating: true,
            reducedMotion: false
        )
        overlay.contentView = NSHostingView(rootView: view)
        overlay.setFrame(finalFrame, display: true)
        overlay.orderFrontRegardless()

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(LiquidRevealPhysics.totalDuration + 0.02))
            guard !Task.isCancelled else { return }
            self?.cancel()
        }
    }

    public func cancel() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> LiquidSplashPanel {
        if let panel { return panel }
        let created = LiquidSplashPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.ignoresMouseEvents = true
        created.hasShadow = false
        created.level = .statusBar + 1
        created.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        self.panel = created
        return created
    }
}
