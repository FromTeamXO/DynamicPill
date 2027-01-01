import AppKit
import CoreGraphics
import Foundation

public struct DisplayInfo: Equatable, Sendable, Identifiable {
    public let id: UInt32
    public let name: String
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let safeAreaTop: CGFloat
    public let auxiliaryLeftWidth: CGFloat?
    public let auxiliaryRightWidth: CGFloat?

    public var hasNotch: Bool {
        safeAreaTop > 0 && auxiliaryLeftWidth != nil && auxiliaryRightWidth != nil
    }

    public var notchWidth: CGFloat? {
        guard hasNotch, let left = auxiliaryLeftWidth, let right = auxiliaryRightWidth else { return nil }
        return max(0, frame.width - left - right)
    }

    public init(
        id: UInt32,
        name: String,
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat = 0,
        auxiliaryLeftWidth: CGFloat? = nil,
        auxiliaryRightWidth: CGFloat? = nil
    ) {
        self.id = id
        self.name = name
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryLeftWidth = auxiliaryLeftWidth
        self.auxiliaryRightWidth = auxiliaryRightWidth
    }

    @MainActor
    public init(screen: NSScreen) {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        let displayID = number?.uint32Value ?? 0
        self.init(
            id: displayID,
            name: screen.localizedName,
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
            auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width
        )
    }
}

public enum DisplayResolver {
    /// Resolves which displays should host the capsule/notch overlay.
    /// - `.primary`: first display (main/primary).
    /// - `.specific`: returns the preferred display if connected; falls back to primary
    ///   without overwriting `preferredID` so reconnection restores the user's choice.
    /// - `.allDisplays`: returns all connected displays.
    public static func resolve(
        displays: [DisplayInfo],
        selection: DisplaySelectionMode,
        preferredID: UInt32?
    ) -> [DisplayInfo] {
        guard !displays.isEmpty else { return [] }
        switch selection {
        case .primary:
            return [displays[0]]
        case .specific:
            if let preferredID, let match = displays.first(where: { $0.id == preferredID }) {
                return [match]
            }
            return [displays[0]]
        case .allDisplays:
            return displays
        }
    }

    /// Computes the top-center window frame for the compact capsule or notch overlay.
    /// On notched displays, aligns flush with the top edge of the physical display.
    /// On non-notched displays, floats slightly below the top edge as a centered capsule.
    public static func anchorRect(
        for display: DisplayInfo,
        capsuleSize: CGSize,
        floatingTopInset: CGFloat = 6
    ) -> CGRect {
        let width = min(capsuleSize.width, max(80, display.frame.width - 24))
        let height: CGFloat
        let y: CGFloat
        if display.hasNotch {
            height = max(capsuleSize.height, display.safeAreaTop)
            y = display.frame.maxY - height
        } else {
            height = capsuleSize.height
            y = display.frame.maxY - floatingTopInset - height
        }
        let x = display.frame.midX - width / 2
        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }

    /// Computes the anchor rect for the expanded panel centered below the capsule/notch.
    public static func expandedPanelOrigin(
        for display: DisplayInfo,
        anchorRect: CGRect,
        panelSize: CGSize,
        gap: CGFloat = 6
    ) -> CGPoint {
        let rawX = anchorRect.midX - panelSize.width / 2
        let minX = display.visibleFrame.minX + 8
        let maxX = max(minX, display.visibleFrame.maxX - panelSize.width - 8)
        let x = min(max(rawX, minX), maxX)
        let y = max(display.visibleFrame.minY + 8, anchorRect.minY - gap - panelSize.height)
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    @MainActor
    public static func connectedDisplays() -> [DisplayInfo] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return [] }
        // Keep primary screen (NSScreen.main or first) at index 0.
        let infos = screens.map { DisplayInfo(screen: $0) }
        return infos
    }

    @MainActor
    public static func screen(for displayID: UInt32) -> NSScreen? {
        NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == displayID
        }
    }
}

@MainActor
public enum FullscreenDetector {
    /// Returns true when the system menu bar is auto-hidden in fullscreen mode.
    public static func isMenuBarHiddenForFullscreen() -> Bool {
        !NSMenu.menuBarVisible()
    }
}
