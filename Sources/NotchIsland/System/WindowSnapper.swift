import AppKit
import ApplicationServices
import Combine
import Foundation

enum WindowSnapZone: String, CaseIterable, Identifiable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case maximize
    case center70

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .maximize: return "Maximize"
        case .center70: return "Center 70%"
        }
    }

    var symbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .maximize: return "arrow.up.left.and.arrow.down.right"
        case .center70: return "rectangle.center.inset.filled"
        }
    }
}

/// Magnetic notch window snapping using opt-in macOS Accessibility (`AXUIElement`).
/// Performs zero polling and never invokes `AXIsProcessTrustedWithOptions`.
@MainActor
final class WindowSnapper: ObservableObject {
    @Published private(set) var permissionDenied: Bool = false
    @Published private(set) var lastSnapZone: WindowSnapZone?
    @Published private(set) var lastError: String?

    private let trustCheck: () -> Bool
    private let applyHandler: ((WindowSnapZone) -> Bool)?
    private var lastExternalAppPID: pid_t?
    nonisolated(unsafe) private var activationObserver: (any NSObjectProtocol)?

    init(
        trustCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        applyHandler: ((WindowSnapZone) -> Bool)? = nil
    ) {
        self.trustCheck = trustCheck
        self.applyHandler = applyHandler
        if applyHandler == nil {
            if let current = NSWorkspace.shared.frontmostApplication,
               current.bundleIdentifier != Bundle.main.bundleIdentifier,
               current.activationPolicy == .regular {
                self.lastExternalAppPID = current.processIdentifier
            }
            self.activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                let pid = app.processIdentifier
                let bundleID = app.bundleIdentifier
                let isRegular = app.activationPolicy == .regular
                Task { @MainActor [weak self] in
                    guard let self,
                          isRegular,
                          bundleID != Bundle.main.bundleIdentifier else {
                        return
                    }
                    self.lastExternalAppPID = pid
                }
            }
        }
    }

    deinit {
        if let observer = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            activationObserver = nil
        }
    }

    /// Computes the target window frame in AppKit bottom-left origin coordinates.
    nonisolated static func targetFrame(for zone: WindowSnapZone, in visibleFrame: CGRect) -> CGRect {
        let x = visibleFrame.minX
        let y = visibleFrame.minY
        let w = visibleFrame.width
        let h = visibleFrame.height
        let halfW = (w * 0.5).rounded()
        let halfH = (h * 0.5).rounded()

        switch zone {
        case .leftHalf:
            return CGRect(x: x, y: y, width: halfW, height: h)
        case .rightHalf:
            return CGRect(x: x + halfW, y: y, width: w - halfW, height: h)
        case .bottomHalf:
            return CGRect(x: x, y: y, width: w, height: halfH)
        case .topHalf:
            return CGRect(x: x, y: y + halfH, width: w, height: h - halfH)
        case .maximize:
            return CGRect(x: x, y: y, width: w, height: h)
        case .center70:
            let cw = (w * 0.7).rounded()
            let ch = (h * 0.8).rounded()
            return CGRect(
                x: (x + (w - cw) * 0.5).rounded(),
                y: (y + (h - ch) * 0.5).rounded(),
                width: cw,
                height: ch
            )
        }
    }

    /// Converts an AppKit bottom-left origin rect to Accessibility top-left origin coordinates.
    nonisolated static func appKitToAXRect(_ rect: CGRect, primaryScreenMaxY: CGFloat) -> CGRect {
        CGRect(
            x: rect.origin.x,
            y: primaryScreenMaxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    @discardableResult
    func snapFrontmostWindow(to zone: WindowSnapZone) -> Bool {
        guard trustCheck() else {
            permissionDenied = true
            lastError = "Accessibility permission required"
            return false
        }
        permissionDenied = false

        if let applyHandler {
            let succeeded = applyHandler(zone)
            if succeeded {
                lastSnapZone = zone
                lastError = nil
            } else {
                lastError = "Could not snap frontmost window"
            }
            return succeeded
        }

        return applyAXSnap(to: zone)
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func resolveTargetApplication() -> NSRunningApplication? {
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier {
            if frontmost.activationPolicy == .regular {
                lastExternalAppPID = frontmost.processIdentifier
            }
            return frontmost
        }
        if let pid = lastExternalAppPID,
           let previous = NSRunningApplication(processIdentifier: pid),
           !previous.isTerminated,
           previous.activationPolicy == .regular,
           previous.bundleIdentifier != Bundle.main.bundleIdentifier {
            return previous
        }
        return nil
    }

    private func applyAXSnap(to zone: WindowSnapZone) -> Bool {
        guard let app = resolveTargetApplication() else {
            lastError = "Focus another app window to snap"
            return false
        }

        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var focusedRef: CFTypeRef?
        let focusStatus = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef)
        guard focusStatus == .success,
              let focusedRef,
              CFGetTypeID(focusedRef) == AXUIElementGetTypeID() else {
            lastError = "No focused window found"
            return false
        }
        let window = unsafeDowncast(focusedRef, to: AXUIElement.self)

        guard let primaryScreenMaxY = NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY else {
            lastError = "No display available"
            return false
        }
        guard let targetScreen = resolveScreen(for: window, primaryScreenMaxY: primaryScreenMaxY) else {
            lastError = "No display available"
            return false
        }

        let appKitFrame = Self.targetFrame(for: zone, in: targetScreen.visibleFrame)
        let axFrame = Self.appKitToAXRect(appKitFrame, primaryScreenMaxY: primaryScreenMaxY)

        var origin = axFrame.origin
        var size = axFrame.size
        guard let posValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size) else {
            lastError = "Failed to encode target window geometry"
            return false
        }

        // Apply position -> size -> position so cross-display moves and min/max clamping settle cleanly.
        let posFirst = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)
        let sizeStatus = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        let posSecond = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posValue)

        guard sizeStatus == .success, posFirst == .success || posSecond == .success else {
            lastError = "Window does not allow resizing or repositioning"
            return false
        }

        lastSnapZone = zone
        lastError = nil
        return true
    }

    private func resolveScreen(for window: AXUIElement, primaryScreenMaxY: CGFloat) -> NSScreen? {
        if let currentAX = currentAXFrame(of: window) {
            let appKitRect = CGRect(
                x: currentAX.origin.x,
                y: primaryScreenMaxY - currentAX.maxY,
                width: currentAX.width,
                height: currentAX.height
            )
            let center = CGPoint(x: appKitRect.midX, y: appKitRect.midY)
            if let containing = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                return containing
            }
            if let bestOverlap = NSScreen.screens.max(by: { lhs, rhs in
                let la = lhs.frame.intersection(appKitRect)
                let ra = rhs.frame.intersection(appKitRect)
                let lArea = la.isNull ? 0 : la.width * la.height
                let rArea = ra.isNull ? 0 : ra.width * ra.height
                return lArea < rArea
            }), !bestOverlap.frame.intersection(appKitRect).isNull {
                return bestOverlap
            }
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func currentAXFrame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        let posVal = unsafeDowncast(posRef, to: AXValue.self)
        let sizeVal = unsafeDowncast(sizeRef, to: AXValue.self)
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }
}
