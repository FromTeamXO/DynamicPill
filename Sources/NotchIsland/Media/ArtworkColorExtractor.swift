import AppKit
import SwiftUI

enum ArtworkColorExtractor {
    static let defaultAccent = Color(red: 0.85, green: 0.72, blue: 0.60)

    /// Extracts a vibrant, readable accent color from album artwork by sampling
    /// a downscaled 16x16 bitmap and favoring saturated, mid-to-high luminance pixels.
    static func extractAccent(from image: NSImage?) -> Color {
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return defaultAccent
        }

        let size = 16
        let bytesPerPixel = 4
        let bytesPerRow = size * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: size * size * bytesPerPixel)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &pixels,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ) else {
            return defaultAccent
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var bestScore: Double = -1
        var bestR: Double = 0.85
        var bestG: Double = 0.72
        var bestB: Double = 0.60

        var sumR: Double = 0
        var sumG: Double = 0
        var sumB: Double = 0
        var count: Double = 0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255.0
            guard a > 0.2 else { continue }
            let r = Double(pixels[i]) / 255.0 / a
            let g = Double(pixels[i + 1]) / 255.0 / a
            let b = Double(pixels[i + 2]) / 255.0 / a

            let maxC = max(r, g, b)
            let minC = min(r, g, b)
            let delta = maxC - minC
            let lum = 0.299 * r + 0.587 * g + 0.114 * b
            let sat = maxC > 0 ? delta / maxC : 0

            sumR += r
            sumG += g
            sumB += b
            count += 1

            // Avoid near-black and near-white pixels; boost saturated mid-bright hues.
            let lumWeight = (lum > 0.16 && lum < 0.88) ? 1.0 : 0.25
            let score = (sat * 2.2 + 0.25) * lumWeight * (0.5 + maxC * 0.5)
            if score > bestScore {
                bestScore = score
                bestR = r
                bestG = g
                bestB = b
            }
        }

        if bestScore < 0.35, count > 0 {
            bestR = sumR / count
            bestG = sumG / count
            bestB = sumB / count
        }

        // Lift darkness slightly so keylines and waveforms pop on #000000 PROLED black.
        let nsColor = NSColor(
            srgbRed: min(max(bestR, 0), 1),
            green: min(max(bestG, 0), 1),
            blue: min(max(bestB, 0), 1),
            alpha: 1
        )
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
        nsColor.getHue(&h, saturation: &s, brightness: &br, alpha: &al)
        let boostedBrightness = max(br, 0.72)
        let boostedSat = s > 0.08 ? max(s, 0.45) : s
        return Color(hue: Double(h), saturation: Double(boostedSat), brightness: Double(boostedBrightness))
    }
}
