import AppKit
import Foundation

/// Public `NSColorSampler`-based eyedropper (zero Screen Recording TCC prompt).
@MainActor
enum ColorEyedropper {
    /// Converts any `NSColor` to uppercase `#RRGGBB` in sRGB color space.
    static func hexString(from color: NSColor) -> String {
        guard let srgb = color.usingColorSpace(.sRGB) else {
            return "#000000"
        }
        let r = min(255, max(0, Int((srgb.redComponent * 255.0).rounded())))
        let g = min(255, max(0, Int((srgb.greenComponent * 255.0).rounded())))
        let b = min(255, max(0, Int((srgb.blueComponent * 255.0).rounded())))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// Presents the system color sampler, copies `#RRGGBB` to the general pasteboard, and calls `completion`.
    static func pickAndCopy(completion: @escaping @MainActor (String?) -> Void) {
        let sampler = NSColorSampler()
        sampler.show { color in
            Task { @MainActor in
                guard let color else {
                    completion(nil)
                    return
                }
                let hex = hexString(from: color)
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(hex, forType: .string)
                completion(hex)
            }
        }
    }
}
