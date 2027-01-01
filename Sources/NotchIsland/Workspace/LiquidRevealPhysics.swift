import CoreGraphics
import Foundation

public struct LiquidDroplet: Equatable, Sendable {
    public let x: CGFloat
    public let y: CGFloat
    public let radius: CGFloat
    public let opacity: CGFloat

    public init(x: CGFloat, y: CGFloat, radius: CGFloat, opacity: CGFloat) {
        self.x = x
        self.y = y
        self.radius = radius
        self.opacity = opacity
    }
}

public struct LiquidRevealFrame: Equatable, Sendable {
    public let elapsed: TimeInterval
    public let progress: CGFloat
    public let isFinished: Bool
    public let scaleFactor: CGFloat

    public let flowProgress: CGFloat
    public let flowWidth: CGFloat
    public let flowOpacity: CGFloat

    public let dropActive: Bool
    public let dropCenterX: CGFloat
    public let dropCenterY: CGFloat
    public let dropRadiusX: CGFloat
    public let dropRadiusY: CGFloat
    public let neckWidth: CGFloat
    public let dropOpacity: CGFloat

    public let rippleActive: Bool
    public let rippleRadius: CGFloat
    public let rippleOpacity: CGFloat

    public let microDroplets: [LiquidDroplet]
    public let bloom: CGFloat
}

public enum LiquidRevealPhysics {
    public static let totalDuration: TimeInterval = 0.92
    public static let islandRevealDelay: TimeInterval = 0.68
    public static let stage1End: TimeInterval = 0.42
    public static let stage2End: TimeInterval = 0.66

    private static let launchAnglesDegrees: [Double] = [210, 242, 298, 330]
    private static let launchSpeedFactors: [Double] = [125, 170, 170, 125]

    public static func scaleFactor(for height: CGFloat) -> CGFloat {
        max(0.6, height / 34.0)
    }

    public static func clampedCornerRadius(height: CGFloat, cornerRadius: CGFloat) -> CGFloat {
        min(max(0, cornerRadius), max(0, 0.45 * height))
    }

    /// Length along one symmetric half of the notch contour:
    /// vertical edge + 90-degree bottom corner arc + half of the bottom flat edge.
    public static func halfContourLength(width: CGFloat, height: CGFloat, cornerRadius: CGFloat) -> CGFloat {
        let safeW = max(0, width)
        let safeH = max(0, height)
        let r = clampedCornerRadius(height: safeH, cornerRadius: cornerRadius)
        let vertical = max(0, safeH - r)
        let arc = 0.5 * CGFloat.pi * r
        let horizontal = max(0, safeW * 0.5 - r)
        return vertical + arc + horizontal
    }

    /// Exponential tail intensity behind the traveling flow front.
    public static func trailIntensity(deltaS: CGFloat, halfLength: CGFloat, decayK: CGFloat = 4.2) -> CGFloat {
        guard deltaS >= 0, halfLength > 0 else { return 0 }
        return CGFloat(exp(-Double(decayK * (deltaS / halfLength))))
    }

    /// Analytical step response of a damped harmonic oscillator starting from 0 and settling to 1.
    public static func dampedOscillator(t: Double, omega0: Double = 16.0, zeta: Double = 0.78) -> Double {
        guard t > 0, omega0 > 0 else { return 0 }
        if zeta < 1.0 {
            let root = sqrt(1.0 - zeta * zeta)
            let wd = omega0 * root
            let decay = exp(-zeta * omega0 * t)
            return 1.0 - decay * (cos(wd * t) + (zeta / root) * sin(wd * t))
        } else if zeta == 1.0 {
            let decay = exp(-omega0 * t)
            return 1.0 - decay * (1.0 + omega0 * t)
        } else {
            let root = sqrt(zeta * zeta - 1.0)
            let r1 = -omega0 * (zeta - root)
            let r2 = -omega0 * (zeta + root)
            return 1.0 - (r2 * exp(r1 * t) - r1 * exp(r2 * t)) / (r2 - r1)
        }
    }

    public static func evaluate(
        elapsed: TimeInterval,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        reducedMotion: Bool = false
    ) -> LiquidRevealFrame {
        let safeW = max(0, width)
        let safeH = max(0, height)
        let u = scaleFactor(for: safeH)
        let midX = safeW * 0.5

        if reducedMotion || elapsed >= totalDuration {
            return LiquidRevealFrame(
                elapsed: max(0, min(elapsed, totalDuration)),
                progress: 1.0,
                isFinished: true,
                scaleFactor: u,
                flowProgress: 1.0,
                flowWidth: 0,
                flowOpacity: 0,
                dropActive: false,
                dropCenterX: midX,
                dropCenterY: safeH,
                dropRadiusX: 0,
                dropRadiusY: 0,
                neckWidth: 0,
                dropOpacity: 0,
                rippleActive: false,
                rippleRadius: 0,
                rippleOpacity: 0,
                microDroplets: [],
                bloom: 1.0
            )
        }

        let t = max(0, elapsed)
        let overallProgress = CGFloat(t / totalDuration)

        let flowProgress: CGFloat
        let flowWidth: CGFloat
        let flowOpacity: CGFloat

        var dropActive = false
        var dropCenterX = midX
        var dropCenterY = safeH
        var dropRadiusX: CGFloat = 0
        var dropRadiusY: CGFloat = 0
        var neckWidth: CGFloat = 0
        var dropOpacity: CGFloat = 0

        var rippleActive = false
        var rippleRadius: CGFloat = 0
        var rippleOpacity: CGFloat = 0

        var droplets: [LiquidDroplet] = []

        if t < stage1End {
            let t1 = t / stage1End
            flowProgress = CGFloat(1.0 - pow(1.0 - t1, 3.0))
            flowWidth = u * CGFloat(2.6 + 2.0 * t1 * t1)
            flowOpacity = 1.0
        } else if t < stage2End {
            let t2 = (t - stage1End) / (stage2End - stage1End)
            flowProgress = 1.0
            flowWidth = u * CGFloat(4.6 * (1.0 - 0.35 * t2))
            flowOpacity = CGFloat(1.0 - 0.45 * t2)

            // Pendant drop with exact volume/area conservation: a * b = R0^2.
            let r0 = 4.6 * u
            let stretch = CGFloat(1.0 + 0.45 * sin(t2 * .pi * 0.5))
            dropActive = true
            dropRadiusY = r0 * stretch
            dropRadiusX = (r0 * r0) / dropRadiusY
            dropCenterX = midX
            dropCenterY = safeH + dropRadiusY * 0.55 + u * CGFloat(2.8 * t2 + 6.5 * t2 * t2)
            neckWidth = max(0, 5.2 * u * CGFloat(pow(max(0.0, 1.0 - t2), 1.8)))
            dropOpacity = 1.0
        } else {
            let t3 = (t - stage2End) / (totalDuration - stage2End)
            flowProgress = 1.0
            flowWidth = u * 2.4
            flowOpacity = max(0, CGFloat(0.65 * (1.0 - t3 * 1.35)))

            rippleActive = true
            rippleRadius = u * CGFloat(4.0 + 34.0 * sqrt(t3))
            rippleOpacity = CGFloat(pow(max(0.0, 1.0 - t3), 1.35))

            let tau = (totalDuration - stage2End) * t3
            let drag = (1.0 - exp(-2.4 * tau)) / 2.4
            let gravity = 280.0 * Double(u)
            let originY = Double(safeH) + 12.0 * Double(u)
            let dropAlpha = CGFloat(max(0.0, 1.0 - pow(t3, 1.3)))

            droplets.reserveCapacity(launchAnglesDegrees.count)
            for i in 0..<launchAnglesDegrees.count {
                let rad = launchAnglesDegrees[i] * .pi / 180.0
                let speed = launchSpeedFactors[i] * Double(u)
                let vx = cos(rad) * speed
                let vy = -sin(rad) * speed
                let dx = Double(midX) + vx * drag
                let dy = originY + vy * drag + 0.5 * gravity * tau * tau
                let r = max(0.4, 2.2 * u * CGFloat(1.0 - 0.6 * t3))
                droplets.append(LiquidDroplet(
                    x: CGFloat(dx),
                    y: CGFloat(dy),
                    radius: r,
                    opacity: dropAlpha
                ))
            }
        }

        let bloom: CGFloat = t < stage1End
            ? 0
            : CGFloat(dampedOscillator(t: t - stage1End, omega0: 16.0, zeta: 0.78))

        return LiquidRevealFrame(
            elapsed: t,
            progress: overallProgress,
            isFinished: false,
            scaleFactor: u,
            flowProgress: flowProgress,
            flowWidth: flowWidth,
            flowOpacity: flowOpacity,
            dropActive: dropActive,
            dropCenterX: dropCenterX,
            dropCenterY: dropCenterY,
            dropRadiusX: dropRadiusX,
            dropRadiusY: dropRadiusY,
            neckWidth: neckWidth,
            dropOpacity: dropOpacity,
            rippleActive: rippleActive,
            rippleRadius: rippleRadius,
            rippleOpacity: rippleOpacity,
            microDroplets: droplets,
            bloom: bloom
        )
    }
}
