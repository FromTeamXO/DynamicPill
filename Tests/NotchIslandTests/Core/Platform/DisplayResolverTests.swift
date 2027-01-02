import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("DisplayResolver")
@MainActor
struct DisplayResolverTests {
    @Test("Multi-display resolution handles disconnect fallback and reconnect")
    func displayResolution() {
        let builtIn = DisplayInfo(
            id: 1,
            name: "Built-in",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxiliaryLeftWidth: 660,
            auxiliaryRightWidth: 660
        )
        let external = DisplayInfo(
            id: 2,
            name: "Studio Display",
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415)
        )

        #expect(builtIn.hasNotch == true)
        #expect(external.hasNotch == false)

        // Default primary
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .primary, preferredID: nil) == [builtIn])

        // Specific display connected
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .specific, preferredID: 2) == [external])

        // Specific display disconnected -> fallback to primary without forgetting preferredID
        #expect(DisplayResolver.resolve(displays: [builtIn], selection: .specific, preferredID: 2) == [builtIn])

        // Reconnected -> restores preferred display
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .specific, preferredID: 2) == [external])

        // All displays
        #expect(DisplayResolver.resolve(displays: [builtIn, external], selection: .allDisplays, preferredID: nil) == [builtIn, external])
    }


    @Test("Notch overlay sits flush at top edge; floating capsule insets from top")
    func anchorGeometry() {
        let notched = DisplayInfo(
            id: 1, name: "Notch",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38, auxiliaryLeftWidth: 660, auxiliaryRightWidth: 660
        )
        let notchRect = DisplayResolver.anchorRect(for: notched, capsuleSize: CGSize(width: 240, height: 32))
        #expect(notchRect.maxY == notched.frame.maxY)
        #expect(abs(notchRect.midX - notched.frame.midX) <= 1)

        let flat = DisplayInfo(
            id: 2, name: "Flat",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055)
        )
        let floatRect = DisplayResolver.anchorRect(for: flat, capsuleSize: CGSize(width: 200, height: 34), floatingTopInset: 6)
        #expect(floatRect.maxY == flat.frame.maxY - 6)
        #expect(abs(floatRect.midX - flat.frame.midX) <= 1)
    }
}
