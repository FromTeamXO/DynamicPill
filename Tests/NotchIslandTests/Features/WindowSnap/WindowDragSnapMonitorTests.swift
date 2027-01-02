import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 5 — WindowDragSnapMonitor")
@MainActor
struct WindowDragSnapMonitorTests {
    @Test("Trigger band and even 6-zone mapping behave accurately")
    func geometryHelpers() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: 720, y: 895), screenFrame: screen) == true)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: 720, y: 886), screenFrame: screen) == true)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: 720, y: 860), screenFrame: screen) == false)
        #expect(WindowDragSnapMonitor.isInNotchTriggerBand(point: CGPoint(x: -5, y: 895), screenFrame: screen) == false)

        let strip = CGRect(x: 500, y: 800, width: 600, height: 54)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 520, y: 820), in: strip) == .leftHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 650, y: 820), in: strip) == .rightHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 750, y: 820), in: strip) == .topHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 850, y: 820), in: strip) == .bottomHalf)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 950, y: 820), in: strip) == .maximize)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 1080, y: 820), in: strip) == .center70)
        #expect(WindowDragSnapMonitor.zone(for: CGPoint(x: 400, y: 820), in: strip) == nil)
    }

    @Test("Denied trust fails closed and simulated drag/drop fires hover and snap callbacks")
    func trustAndSimulation() {
        let (suiteName, defaults) = makeTestDefaults("dragsnap")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let denied = WindowDragSnapMonitor(defaults: defaults, trustCheck: { false }, installMonitors: false)
        denied.setEnabled(true)
        #expect(denied.permissionDenied == true)
        #expect(denied.isEnabled == false)

        let allowed = WindowDragSnapMonitor(defaults: defaults, trustCheck: { true }, installMonitors: false)
        var hoverEvents: [WindowSnapZone?] = []
        var snapEvents: [WindowSnapZone] = []
        allowed.onHoverZoneChanged = { hoverEvents.append($0) }
        allowed.onSnapRequested = { snapEvents.append($0) }

        allowed.setEnabled(true)
        #expect(allowed.isEnabled == true)

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let strip = CGRect(x: 500, y: 800, width: 600, height: 54)
        allowed.simulateDragPoint(CGPoint(x: 720, y: 895), screenFrame: screen, overlayRect: strip)
        #expect(allowed.isDraggingNearNotch == true)

        allowed.simulateDragPoint(CGPoint(x: 520, y: 820), screenFrame: screen, overlayRect: strip)
        #expect(allowed.hoveredZone == .leftHalf)
        #expect(hoverEvents.contains(.leftHalf))

        allowed.simulateMouseUp()
        #expect(snapEvents == [.leftHalf])
        #expect(allowed.isDraggingNearNotch == false)
        #expect(allowed.hoveredZone == nil)
    }
}

@Suite("Wave 6A — WindowDragSnap Sleep Recovery")
@MainActor
struct WindowDragSnapSleepRecoveryTests {
    @Test("WindowDragSnapMonitor preserves isEnabled across pauseForSleep/resumeAfterWake and accepts capsuleRectProvider")
    func dragSnapSleepRecovery() {
        let (suiteName, defaults) = makeTestDefaults("w6-dragsnap")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let monitor = WindowDragSnapMonitor(defaults: defaults, trustCheck: { true }, installMonitors: false)
        monitor.capsuleRectProvider = { CGRect(x: 620, y: 868, width: 200, height: 32) }
        #expect(monitor.capsuleRectProvider?() != nil)

        monitor.setEnabled(true)
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let strip = CGRect(x: 500, y: 800, width: 440, height: 54)
        monitor.simulateDragPoint(CGPoint(x: 720, y: 895), screenFrame: screen, overlayRect: strip)
        #expect(monitor.isDraggingNearNotch == true)

        monitor.pauseForSleep()
        #expect(monitor.isEnabled == true)
        #expect(monitor.isDraggingNearNotch == false)
        #expect(monitor.hoveredZone == nil)

        monitor.resumeAfterWake()
        #expect(monitor.isEnabled == true)
        #expect(monitor.permissionDenied == false)
    }
}
