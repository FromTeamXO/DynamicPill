import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 2 — WindowSnapper")
@MainActor
struct WindowSnapperTests {
    @Test("targetFrame calculates all 6 zones accurately on secondary display with non-zero origin")
    func targetFrameGeometry() {
        let visible = CGRect(x: 1920, y: 120, width: 1440, height: 900)
        #expect(WindowSnapper.targetFrame(for: .leftHalf, in: visible) == CGRect(x: 1920, y: 120, width: 720, height: 900))
        #expect(WindowSnapper.targetFrame(for: .rightHalf, in: visible) == CGRect(x: 2640, y: 120, width: 720, height: 900))
        #expect(WindowSnapper.targetFrame(for: .bottomHalf, in: visible) == CGRect(x: 1920, y: 120, width: 1440, height: 450))
        #expect(WindowSnapper.targetFrame(for: .topHalf, in: visible) == CGRect(x: 1920, y: 570, width: 1440, height: 450))
        #expect(WindowSnapper.targetFrame(for: .maximize, in: visible) == visible)
        #expect(WindowSnapper.targetFrame(for: .center70, in: visible) == CGRect(x: 2136, y: 210, width: 1008, height: 720))
    }

    @Test("appKitToAXRect flips bottom-left AppKit Y to top-left AX Y")
    func coordinateConversion() {
        let appKit = CGRect(x: 100, y: 200, width: 500, height: 300)
        let ax = WindowSnapper.appKitToAXRect(appKit, primaryScreenMaxY: 982)
        #expect(ax == CGRect(x: 100, y: 482, width: 500, height: 300))
    }

    @Test("snapFrontmostWindow fails closed when untrusted and records lastSnapZone when allowed")
    func trustGatingAndApplyHandler() {
        let denied = WindowSnapper(trustCheck: { false }) { _ in true }
        #expect(denied.snapFrontmostWindow(to: .leftHalf) == false)
        #expect(denied.permissionDenied == true)
        #expect(denied.lastSnapZone == nil)
        #expect(denied.lastError == "Accessibility permission required")

        var appliedZones: [WindowSnapZone] = []
        let allowed = WindowSnapper(trustCheck: { true }) { zone in
            appliedZones.append(zone)
            return true
        }
        #expect(allowed.snapFrontmostWindow(to: .center70) == true)
        #expect(allowed.permissionDenied == false)
        #expect(allowed.lastSnapZone == .center70)
        #expect(allowed.lastError == nil)
        #expect(appliedZones == [.center70])
    }
}
