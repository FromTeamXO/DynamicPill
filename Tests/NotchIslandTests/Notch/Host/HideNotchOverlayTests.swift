import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("HideNotchOverlayController")
@MainActor
struct HideNotchOverlayTests {
    @Test("HideNotchOverlayController.overlayFrame handles flat and notched displays")
    func hideNotchOverlayFrames() {
        let flatDisplay = DisplayInfo(
            id: 1,
            name: "Studio Display",
            frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415),
            safeAreaTop: 0,
            auxiliaryLeftWidth: nil,
            auxiliaryRightWidth: nil
        )
        #expect(HideNotchOverlayController.overlayFrame(for: flatDisplay) == nil)

        let notchedPrimary = DisplayInfo(
            id: 2,
            name: "Built-in Retina Display",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxiliaryLeftWidth: 660,
            auxiliaryRightWidth: 660
        )
        #expect(
            HideNotchOverlayController.overlayFrame(for: notchedPrimary)
                == CGRect(x: 0, y: 944, width: 1512, height: 38)
        )

        let notchedSecondary = DisplayInfo(
            id: 3,
            name: "Secondary Notched",
            frame: CGRect(x: -1728, y: 120, width: 1728, height: 1117),
            visibleFrame: CGRect(x: -1728, y: 120, width: 1728, height: 1080),
            safeAreaTop: 37,
            auxiliaryLeftWidth: 760,
            auxiliaryRightWidth: 760
        )
        #expect(
            HideNotchOverlayController.overlayFrame(for: notchedSecondary)
                == CGRect(x: -1728, y: 1200, width: 1728, height: 37)
        )
    }
}
