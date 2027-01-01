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
            primary: Color(red: 0.10, green: 0.92, blue: 1.0),
            secondary: musicAccent ?? Color(red: 0.08, green: 0.50, blue: 1.0),
            core: .white,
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
                        (10.0 * u, 0.28 * baseAlpha * energyBoost, theme.secondary),
                        (5.2 * u, 0.58 * baseAlpha * energyBoost, theme.primary),
                        (2.1 * u, 1.00 * baseAlpha, theme.core)
                    ]
                    for (strokeWidth, opacity, color) in layers {
                        let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
                        context.stroke(leftPath, with: .color(color.opacity(min(1, opacity))), style: style)
                        context.stroke(rightPath, with: .color(color.opacity(min(1, opacity))), style: style)
                    }

                    // Bright luminous wavefront pearls riding the leading tips during Stage 1.
                    if frame.elapsed < LiquidRevealPhysics.stage1End {
                        for isRight in [false, true] {
                            let tip = contourPoint(
                                at: frame.flowProgress,
                                origin: origin,
                                width: w,
                                height: h,
                                cornerRadius: r,
                                rightSide: isRight
                            )
                            let haloR = 5.4 * u
                            let coreR = 2.1 * u
                            let haloRect = CGRect(x: tip.x - haloR, y: tip.y - haloR, width: haloR * 2, height: haloR * 2)
                            let coreRect = CGRect(x: tip.x - coreR, y: tip.y - coreR, width: coreR * 2, height: coreR * 2)
                            context.fill(Path(ellipseIn: haloRect), with: .color(theme.primary.opacity(0.42 * baseAlpha)))
                            context.fill(Path(ellipseIn: coreRect), with: .color(theme.core.opacity(0.98 * baseAlpha)))
                        }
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
                    context.fill(dropPath, with: .color(theme.secondary.opacity(0.32 * alpha)))
                    context.fill(dropPath, with: .color(theme.primary.opacity(0.90 * alpha)))

                    // Glossy inner core sheen.
                    let innerRect = dropRect.insetBy(dx: rx * 0.28, dy: ry * 0.28)
                    context.fill(Path(ellipseIn: innerRect), with: .color(theme.core.opacity(0.28 * alpha)))

                    // Curved upper-left specular crescent highlight.
                    var crescent = Path()
                    crescent.addArc(
                        center: CGPoint(x: cx, y: cy),
                        radius: min(rx, ry) * 0.62,
                        startAngle: .degrees(198),
                        endAngle: .degrees(262),
                        clockwise: false
                    )
                    context.stroke(
                        crescent,
                        with: .color(theme.core.opacity(0.95 * alpha)),
                        style: StrokeStyle(lineWidth: max(1.0, 1.45 * u), lineCap: .round)
                    )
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
                        with: .color(theme.secondary.opacity(0.32 * alpha)),
                        lineWidth: 4.8 * u
                    )
                    context.stroke(
                        ring,
                        with: .color(theme.primary.opacity(0.88 * alpha)),
                        lineWidth: 2.4 * u
                    )

                    // Delicate inner harmonic echo ring (0.72× radius).
                    let echoR = r * 0.72
                    let echoRect = CGRect(x: cx - echoR, y: cy - echoR * 0.42, width: echoR * 2, height: echoR * 0.84)
                    context.stroke(
                        Path(ellipseIn: echoRect),
                        with: .color(theme.core.opacity(0.45 * alpha)),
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

    private func contourPoint(
        at progress: CGFloat,
        origin: CGPoint,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        rightSide: Bool
    ) -> CGPoint {
        let clamped = min(max(progress, 0), 1)
        let xEdge = rightSide ? origin.x + width : origin.x
        let yTop = origin.y
        let yBottom = origin.y + height
        let verticalLen = max(0, height - cornerRadius)
        let arcLen = 0.5 * CGFloat.pi * cornerRadius
        let horizontalLen = max(0, width * 0.5 - cornerRadius)
        let totalLen = verticalLen + arcLen + horizontalLen
        guard totalLen > 0 else { return CGPoint(x: xEdge, y: yTop) }

        var s = clamped * totalLen
        if s <= verticalLen {
            return CGPoint(x: xEdge, y: yTop + s)
        }
        s -= verticalLen
        if cornerRadius > 0 && s <= arcLen {
            let theta = s / cornerRadius
            let cx = rightSide ? xEdge - cornerRadius : xEdge + cornerRadius
            let cy = yBottom - cornerRadius
            let angle = rightSide ? theta : (.pi - theta)
            return CGPoint(x: cx + cos(angle) * cornerRadius, y: cy + sin(angle) * cornerRadius)
        }
        s -= arcLen
        let startX = rightSide ? xEdge - cornerRadius : xEdge + cornerRadius
        let dir: CGFloat = rightSide ? -1 : 1
        return CGPoint(x: startX + dir * min(s, horizontalLen), y: yBottom)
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
        let margin = 58.0 * u
        let dropRoom = 64.0 * u
        let panelFrame = CGRect(
            x: (capsuleRect.minX - margin).rounded(),
            y: (capsuleRect.minY - dropRoom).rounded(),
            width: (capsuleRect.width + margin * 2).rounded(),
            height: (capsuleRect.height + dropRoom).rounded()
        )
        // Inset 2pt from the screen top edge so the top of the edge glow isn't clipped.
        let clampedTop = min(panelFrame.maxY, screen.frame.maxY - 2)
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
