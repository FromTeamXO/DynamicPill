import AppKit
import SwiftUI

enum ArtworkColorExtractor {
    static let defaultAccent = Color(red: 0.85, green: 0.72, blue: 0.60)

    /// Extracts a vibrant, readable accent color from album artwork by sampling
    /// a downscaled 40x40 bitmap and favoring saturated, mid-to-high luminance pixels.
    static func extractAccent(from image: NSImage?) -> Color {
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return defaultAccent
        }

        let size = 40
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

        // Spread votes across adjacent hue bins, including the red wraparound.
        let bins = 24
        var votes = [SIMD4<Double>](repeating: .zero, count: bins)
        var coverage = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[i + 3])
            guard alpha >= 128 else { continue }
            coverage += alpha / 255
            let r = Double(pixels[i]) / alpha
            let g = Double(pixels[i+1]) / alpha
            let b = Double(pixels[i+2]) / alpha
            let high = max(r,g,b)
            let chroma = high - min(r,g,b)
            guard high > 0.09, chroma > 0.035 else { continue }
            let hue = high == r ? (g-b)/chroma : high == g ? 2+(b-r)/chroma : 4+(r-g)/chroma
            let center = Int(((hue + 6) * 4).rounded())
            let weight = alpha / 255 * sqrt(chroma) * (0.55 + 0.45 * chroma / high)
            let sample = SIMD4(r,g,b,1) * weight
            for offset in -2...2 {
                votes[(center + offset) % bins] += sample * (1 - Double(abs(offset)) / 3)
            }
        }
        guard coverage > 0 else { return defaultAccent }
        guard let winner = votes.max(by: { $0.w < $1.w }), winner.w > coverage * 0.025 else {
            return Color(white: 0.78)
        }
        let rgb = winner / winner.w
        let peak = max(rgb.x, rgb.y, rgb.z)
        // Scale all channels together to preserve the cover's hue and saturation.
        let gain = min(0.96, max(0.74, peak)) / peak
        return Color(red: rgb.x * gain, green: rgb.y * gain, blue: rgb.z * gain)
    }
}
