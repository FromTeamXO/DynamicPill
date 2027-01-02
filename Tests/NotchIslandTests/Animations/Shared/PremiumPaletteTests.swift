import AppKit
import SwiftUI
import Testing
@testable import NotchIsland

@Suite("PremiumPalette")
@MainActor
struct PremiumPaletteTests {
    @Test("PremiumPalette.calmAccent clamps neon saturation and brightness and preserves fallback")
    func calmAccentClamping() {
        func hsb(_ color: Color) -> (h: Double, s: Double, b: Double) {
            let rgb = NSColor(color).usingColorSpace(.sRGB)!
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (Double(h), Double(s), Double(b))
        }

        let neon = hsb(PremiumPalette.calmAccent(from: Color(hue: 0.52, saturation: 1.0, brightness: 1.0)))
        #expect(abs(neon.h - 0.52) < 0.01)
        #expect(neon.s <= 0.6201)
        #expect(neon.b >= 0.7199 && neon.b <= 0.9001)

        let dark = hsb(PremiumPalette.calmAccent(from: Color(hue: 0.85, saturation: 0.95, brightness: 0.25)))
        #expect(abs(dark.h - 0.85) < 0.01)
        #expect(dark.s <= 0.6201)
        #expect(dark.b >= 0.7199 && dark.b <= 0.9001)

        let fallbackExpected = hsb(PremiumPalette.champagne)
        let achromaticWhite = hsb(PremiumPalette.calmAccent(from: .white, fallback: PremiumPalette.champagne))
        let achromaticGray = hsb(PremiumPalette.calmAccent(from: .gray, fallback: PremiumPalette.champagne))
        #expect(abs(achromaticWhite.h - fallbackExpected.h) < 0.01)
        #expect(abs(achromaticWhite.s - fallbackExpected.s) < 0.01)
        #expect(abs(achromaticGray.s - fallbackExpected.s) < 0.01)
        #expect(abs(achromaticGray.b - fallbackExpected.b) < 0.01)
    }
}
