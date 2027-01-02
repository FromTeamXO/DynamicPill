import AppKit
import ApplicationServices
import Combine
import Foundation

/// Passive drag-to-notch monitor for magnetic window snapping.
/// Off by default, never calls `AXIsProcessTrustedWithOptions`, and performs 0% work when disabled.
@MainActor
final class WindowDragSnapMonitor: ObservableObject {
    nonisolated static let enabledDefaultsKey = "windowDragSnap.enabled"
    nonisolated static let triggerHeight: CGFloat = 14
    nonisolated static let overlaySize = CGSize(width: 440, height: 54)
    nonisolated static let overlayGapBelowCapsule: CGFloat = 8

    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var isDraggingNearNotch: Bool = false
    @Published private(set) var hoveredZone: WindowSnapZone?
    @Published private(set) var permissionDenied: Bool = false

    var onSnapRequested: ((WindowSnapZone) -> Void)?
    var onHoverZoneChanged: ((WindowSnapZone?) -> Void)?

    private let defaults: UserDefaults?
    private let trustCheck: () -> Bool
    private let installMonitors: Bool
    private let monitorBox = DragMonitorCleanupBox()
    nonisolated(unsafe) private var sleepObserver: (any NSObjectProtocol)?

    init(
        defaults: UserDefaults? = .standard,
        trustCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        installMonitors: Bool = true
    ) {
        self.defaults = defaults
        self.trustCheck = trustCheck
        self.installMonitors = installMonitors
        let savedEnabled = defaults?.bool(forKey: Self.enabledDefaultsKey) ?? false
        if savedEnabled {
            if trustCheck() {
                self.isEnabled = true
                if installMonitors {
                    installGlobalMonitors()
                }
            } else {
                self.isEnabled = false
                self.permissionDenied = true
            }
        }
    }

    deinit {
        if let observer = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            sleepObserver = nil
        }
        monitorBox.removeAll()
    }

    /// Returns `true` when `point` (AppKit screen coordinates) sits inside the top-edge trigger band.
    nonisolated static func isInNotchTriggerBand(
        point: CGPoint,
        screenFrame: CGRect,
        triggerHeight: CGFloat = WindowDragSnapMonitor.triggerHeight
    ) -> Bool {
        point.x >= screenFrame.minX
            && point.x <= screenFrame.maxX
            && point.y >= screenFrame.maxY - triggerHeight
            && point.y <= screenFrame.maxY + 2
    }

    /// Maps `point` evenly across `zones` inside `overlayRect`; returns `nil` when outside.
    nonisolated static func zone(
        for point: CGPoint,
        in overlayRect: CGRect,
        zones: [WindowSnapZone] = WindowSnapZone.allCases
    ) -> WindowSnapZone? {
        guard !zones.isEmpty, overlayRect.width > 0, overlayRect.contains(point) else {
            return nil
        }
        let fraction = (point.x - overlayRect.minX) / overlayRect.width
        let index = min(max(Int(fraction * CGFloat(zones.count)), 0), zones.count - 1)
        return zones[index]
    }

    /// Computes the centered strip rect below `capsuleRect`, clamped cleanly inside `screenVisibleFrame`.
    nonisolated static func overlayFrame(
        for capsuleRect: CGRect,
        in screenVisibleFrame: CGRect,
        size: CGSize = WindowDragSnapMonitor.overlaySize
    ) -> CGRect {
        let rawX = capsuleRect.midX - size.width * 0.5
        let minX = screenVisibleFrame.minX + 8
        let maxX = max(minX, screenVisibleFrame.maxX - size.width - 8)
        let x = min(max(rawX, minX), maxX).rounded()
        let y = max(screenVisibleFrame.minY + 8, capsuleRect.minY - overlayGapBelowCapsule - size.height).rounded()
        return CGRect(x: x, y: y, width: size.width.rounded(), height: size.height.rounded())
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard trustCheck() else {
                permissionDenied = true
                isEnabled = false
                defaults?.set(false, forKey: Self.enabledDefaultsKey)
                removeMonitors()
                resetDragState()
                return
            }
            permissionDenied = false
            isEnabled = true
            defaults?.set(true, forKey: Self.enabledDefaultsKey)
            if installMonitors {
                installGlobalMonitors()
            }
        } else {
            permissionDenied = false
            isEnabled = false
            defaults?.set(false, forKey: Self.enabledDefaultsKey)
            removeMonitors()
            resetDragState()
        }
    }

    func stop() {
        removeMonitors()
        resetDragState()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Deterministic drag-step entry point for unit tests.
    func simulateDragPoint(_ point: CGPoint, screenFrame: CGRect, overlayRect: CGRect) {
        guard isEnabled else { return }
        processDragPoint(point, screenFrame: screenFrame, overlayRect: overlayRect)
    }

    /// Deterministic mouse-up entry point for unit tests.
    func simulateMouseUp() {
        guard isEnabled else {
            resetDragState()
            return
        }
        let chosen = hoveredZone
        resetDragState()
        if let chosen {
            onSnapRequested?(chosen)
        }
    }

    private func processDragPoint(_ point: CGPoint, screenFrame: CGRect, overlayRect: CGRect) {
        let inTrigger = Self.isInNotchTriggerBand(point: point, screenFrame: screenFrame)
        let zoneHit = Self.zone(for: point, in: overlayRect)
        let shouldShow = inTrigger || (isDraggingNearNotch && zoneHit != nil)

        if shouldShow != isDraggingNearNotch {
            isDraggingNearNotch = shouldShow
        }

        let nextZone: WindowSnapZone? = shouldShow ? zoneHit : nil
        if nextZone != hoveredZone {
            hoveredZone = nextZone
            if nextZone != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            }
            onHoverZoneChanged?(nextZone)
        }
    }

    private func resetDragState() {
        if hoveredZone != nil {
            hoveredZone = nil
            onHoverZoneChanged?(nil)
        }
        if isDraggingNearNotch {
            isDraggingNearNotch = false
        }
    }

    private func installGlobalMonitors() {
        guard monitorBox.isEmpty else { return }

        let dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isEnabled else { return }
                let point = NSEvent.mouseLocation
                guard let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -2, dy: -4).contains(point) })
                    ?? NSScreen.main ?? NSScreen.screens.first else {
                    self.resetDragState()
                    return
                }
                // Approximate resting notch capsule rect centered along the screen's top edge.
                let capsuleRect = CGRect(x: screen.frame.midX - 100, y: screen.frame.maxY - 32, width: 200, height: 32)
                let strip = Self.overlayFrame(for: capsuleRect, in: screen.visibleFrame)
                self.processDragPoint(point, screenFrame: screen.frame, overlayRect: strip)
            }
        }
        let upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isDraggingNearNotch || self.hoveredZone != nil else { return }
                self.simulateMouseUp()
            }
        }

        monitorBox.store(drag: dragMonitor, up: upMonitor)
        if sleepObserver == nil {
            sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resetDragState()
                }
            }
        }
    }

    private func removeMonitors() {
        if let observer = sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            sleepObserver = nil
        }
        monitorBox.removeAll()
    }
}

/// Holds AppKit global monitor tokens safely for Swift 6 `deinit` teardown on the main thread.
private final class DragMonitorCleanupBox: @unchecked Sendable {
    private let lock = NSLock()
    private var dragToken: Any?
    private var upToken: Any?

    var isEmpty: Bool {
        lock.lock()
        defer { lock.unlock() }
        return dragToken == nil && upToken == nil
    }

    func store(drag: Any?, up: Any?) {
        lock.lock()
        dragToken = drag
        upToken = up
        lock.unlock()
    }

    func removeAll() {
        lock.lock()
        let drag = dragToken
        let up = upToken
        dragToken = nil
        upToken = nil
        lock.unlock()

        guard drag != nil || up != nil else { return }
        nonisolated(unsafe) let d = drag
        nonisolated(unsafe) let u = up
        if Thread.isMainThread {
            if let d { NSEvent.removeMonitor(d) }
            if let u { NSEvent.removeMonitor(u) }
        } else {
            DispatchQueue.main.async {
                if let d { NSEvent.removeMonitor(d) }
                if let u { NSEvent.removeMonitor(u) }
            }
        }
    }
}
