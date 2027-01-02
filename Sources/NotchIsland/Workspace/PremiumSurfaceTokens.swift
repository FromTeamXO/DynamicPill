import AppKit
import SwiftUI

/// Shared "Obsidian Titanium" quiet-luxury design tokens for notch surfaces.
/// Pure vector fills and hairlines — zero `.blur()`, zero `CIFilter`, zero `.shadow(radius:)`, zero `.mask`.
enum PremiumPalette {
    static let obsidianTop = Color(red: 0.060, green: 0.064, blue: 0.078)
    static let obsidianBottom = Color(red: 0.028, green: 0.030, blue: 0.038)
    static let solidFallback = Color(red: 0.075, green: 0.078, blue: 0.090)

    static let cardRecessed = Color.white.opacity(0.044)
    static let cardElevated = Color.white.opacity(0.078)
    static let cardStroke = Color.white.opacity(0.095)

    static let rimTop = Color.white.opacity(0.20)
    static let rimMid = Color.white.opacity(0.055)
    static let rimBottom = Color.white.opacity(0.105)
    static let specularTop = Color.white.opacity(0.14)

    static let pearl = Color(red: 0.90, green: 0.92, blue: 0.96)
    static let champagne = Color(red: 0.89, green: 0.82, blue: 0.70)

    static let inkPrimary = Color.white.opacity(0.96)
    static let inkSecondary = Color.white.opacity(0.56)
    static let inkTertiary = Color.white.opacity(0.38)

    static let sage = Color(red: 0.243, green: 0.835, blue: 0.596)
    static let amber = Color(red: 0.898, green: 0.663, blue: 0.298)
    static let rose = Color(red: 0.878, green: 0.353, blue: 0.427)
    static let slateBlue = Color(red: 0.48, green: 0.66, blue: 0.88)

    /// Desaturates and balances an arbitrary artwork or semantic accent color so it sits
    /// harmoniously on smoked obsidian without neon glare.
    static func calmAccent(
        from raw: Color,
        fallback: Color = pearl,
        maxSaturation: Double = 0.62,
        minBrightness: Double = 0.72,
        maxBrightness: Double = 0.90
    ) -> Color {
        guard let rgb = NSColor(raw).usingColorSpace(.sRGB) else {
            return fallback
        }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        guard s >= 0.08 else {
            return fallback
        }
        let clampedSaturation = min(maxSaturation, max(0.18, Double(s)))
        let clampedBrightness = min(maxBrightness, max(minBrightness, Double(b)))
        return Color(hue: Double(h), saturation: clampedSaturation, brightness: clampedBrightness)
    }
}

/// Primary smoked-obsidian shell surface with optional desaturated ambient tint,
/// whisper-quiet top sheen, inset specular hairline, and brushed titanium rim.
struct ObsidianTitaniumSurface: View {
    var tint: Color? = nil
    var tintStrength: Double = 0.16
    var cornerRadius: CGFloat = 24
    var lineWidth: CGFloat = 0.65
    var isHovered: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let calmTint = tint.map { PremiumPalette.calmAccent(from: $0) }
        let rimGradient = LinearGradient(
            stops: [
                .init(color: isHovered ? Color.white.opacity(0.28) : PremiumPalette.rimTop, location: 0.0),
                .init(color: isHovered ? Color.white.opacity(0.085) : PremiumPalette.rimMid, location: 0.45),
                .init(color: isHovered ? Color.white.opacity(0.145) : PremiumPalette.rimBottom, location: 1.0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        ZStack {
            if reduceTransparency {
                shape.fill(PremiumPalette.solidFallback)
                if let calmTint, tintStrength > 0 {
                    shape.fill(calmTint.opacity(tintStrength * 0.45))
                }
            } else {
                shape.fill(
                    LinearGradient(
                        colors: [PremiumPalette.obsidianTop, PremiumPalette.obsidianBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                if let calmTint, tintStrength > 0 {
                    shape.fill(
                        RadialGradient(
                            colors: [
                                calmTint.opacity(tintStrength),
                                calmTint.opacity(tintStrength * 0.28),
                                .clear
                            ],
                            center: UnitPoint(x: 0.18, y: 0.16),
                            startRadius: 0,
                            endRadius: 220
                        )
                    )
                }

                // Whisper-quiet vertical top sheen fading smoothly across the upper ~22%.
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(isHovered ? 0.10 : 0.08), location: 0.0),
                            .init(color: Color.white.opacity(isHovered ? 0.028 : 0.02), location: 0.11),
                            .init(color: .clear, location: 0.24)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Crisp 0.5 pt top specular hairline feathered horizontally without `.mask`.
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: isHovered ? Color.white.opacity(0.19) : PremiumPalette.specularTop, location: 0.22),
                            .init(color: isHovered ? Color.white.opacity(0.19) : PremiumPalette.specularTop, location: 0.78),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 0.5)
                    .padding(.horizontal, min(cornerRadius * 0.85, 22))
                    .padding(.top, lineWidth)
                    Spacer(minLength: 0)
                }
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(rimGradient, lineWidth: lineWidth)
        }
        .allowsHitTesting(false)
    }
}

/// Recessed or elevated matte slate inner card with optional calm tint and titanium hairline.
struct ObsidianCardSurface: View {
    var tint: Color? = nil
    var elevated: Bool = false
    var cornerRadius: CGFloat = 18

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let calmTint = tint.map { PremiumPalette.calmAccent(from: $0) }
        let borderColor = calmTint?.opacity(0.24) ?? PremiumPalette.cardStroke

        ZStack {
            shape.fill(elevated ? PremiumPalette.cardElevated : PremiumPalette.cardRecessed)
            if let calmTint {
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: calmTint.opacity(0.10), location: 0.0),
                            .init(color: calmTint.opacity(0.03), location: 0.45),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: 0.55)
        }
        .allowsHitTesting(false)
    }
}
