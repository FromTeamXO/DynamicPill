import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("ColorEyedropper")
@MainActor
struct ColorEyedropperTests {
    @Test("ColorEyedropper formats sRGB colors as uppercase #RRGGBB")
    func colorEyedropperHexFormatting() {
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let green = NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
        let sky = NSColor(srgbRed: 0x38 / 255.0, green: 0xBD / 255.0, blue: 0xF8 / 255.0, alpha: 1)
        let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

        #expect(ColorEyedropper.hexString(from: red) == "#FF0000")
        #expect(ColorEyedropper.hexString(from: green) == "#00FF00")
        #expect(ColorEyedropper.hexString(from: sky) == "#38BDF8")
        #expect(ColorEyedropper.hexString(from: black) == "#000000")
        #expect(ColorEyedropper.hexString(from: white) == "#FFFFFF")
    }
}
