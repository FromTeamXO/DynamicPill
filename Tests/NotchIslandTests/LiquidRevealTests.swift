import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

@Suite("Liquid Reveal Physics, Device Profiles & Notch Geometry")
@MainActor
struct LiquidRevealTests {
    private func makeDefaults(_ name: String = UUID().uuidString) -> UserDefaults {
        let suite = "com.dev.NotchIsland.tests.liquid.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    // MARK: - 1. halfContourLength

    @Test("halfContourLength matches exact geometry across display sizes and clamps corner radius")
    func halfContourLengthGeometry() {
        let cases: [(w: CGFloat, h: CGFloat, r: CGFloat)] = [
            (185, 38, 14), // MacBook Pro 14"
            (212, 38, 14), // MacBook Pro 16"
            (185, 32, 12), // MacBook Air 13"/15"
            (168, 34, 14), // Non-notched floating capsule
            (300, 52, 18), // Future scaled notch display
        ]
        for c in cases {
            let expected = (c.h - c.r) + (0.5 * CGFloat.pi * c.r) + (c.w * 0.5 - c.r)
            let actual = LiquidRevealPhysics.halfContourLength(width: c.w, height: c.h, cornerRadius: c.r)
            #expect(abs(actual - expected) < 1e-4)
        }

        // Corner radius > 0.45 * height must clamp to 0.45 * height
        let clampedR = 0.45 * CGFloat(38)
        let expectedClamped = (38 - clampedR) + (0.5 * CGFloat.pi * clampedR) + (185 * 0.5 - clampedR)
        let actualClamped = LiquidRevealPhysics.halfContourLength(width: 185, height: 38, cornerRadius: 99)
        #expect(abs(actualClamped - expectedClamped) < 1e-4)
    }

    // MARK: - 2. Volume conservation on Stage 2 pendant drop

    @Test("Stage 2 pendant drop conserves cross-sectional area a*b = R0^2")
    func stage2VolumeConservation() {
        let heights: [CGFloat] = [32, 34, 38, 52]
        let times: [TimeInterval] = [0.24, 0.27, 0.30, 0.34, 0.379]

        for h in heights {
            let u = LiquidRevealPhysics.scaleFactor(for: h)
            let r0 = 3.2 * u
            let expectedArea = r0 * r0
            for t in times {
                let frame = LiquidRevealPhysics.evaluate(elapsed: t, width: 185, height: h, cornerRadius: 14)
                #expect(frame.dropActive)
                #expect(frame.dropRadiusY + 1e-9 >= frame.dropRadiusX)
                let area = frame.dropRadiusX * frame.dropRadiusY
                #expect(abs(area - expectedArea) < 1e-4)
            }
        }
    }

    // MARK: - 3. Flow front monotonic & exponential trail intensity

    @Test("Stage 1 flow front grows monotonically 0 -> 1 and trail intensity decays exponentially")
    func flowFrontAndTrailDecay() {
        let samples: [TimeInterval] = [0.0, 0.04, 0.08, 0.12, 0.16, 0.20, 0.24]
        var prev: CGFloat = -1
        for t in samples {
            let frame = LiquidRevealPhysics.evaluate(elapsed: t, width: 185, height: 38, cornerRadius: 14)
            #expect(frame.flowProgress >= prev)
            #expect(frame.flowProgress >= 0 && frame.flowProgress <= 1)
            prev = frame.flowProgress
        }
        let start = LiquidRevealPhysics.evaluate(elapsed: 0.0, width: 185, height: 38, cornerRadius: 14)
        let end = LiquidRevealPhysics.evaluate(elapsed: 0.24, width: 185, height: 38, cornerRadius: 14)
        #expect(abs(start.flowProgress - 0.0) < 1e-6)
        #expect(abs(end.flowProgress - 1.0) < 1e-6)

        // Trail intensity
        let halfL = LiquidRevealPhysics.halfContourLength(width: 185, height: 38, cornerRadius: 14)
        #expect(LiquidRevealPhysics.trailIntensity(deltaS: -1, halfLength: halfL) == 0)
        #expect(LiquidRevealPhysics.trailIntensity(deltaS: -0.001, halfLength: halfL) == 0)
        #expect(abs(LiquidRevealPhysics.trailIntensity(deltaS: 0, halfLength: halfL) - 1.0) < 1e-6)

        let deltas: [CGFloat] = [0, 10, 30, 60, halfL]
        var prevIntensity: CGFloat = 2.0
        for d in deltas {
            let intensity = LiquidRevealPhysics.trailIntensity(deltaS: d, halfLength: halfL)
            #expect(intensity < prevIntensity)
            #expect(intensity > 0 && intensity <= 1)
            prevIntensity = intensity
        }
    }

    // MARK: - 4. Stage 3 ballistic micro-droplets

    @Test("Stage 3 emits 4 symmetric ballistic micro-droplets spreading outward and fading")
    func stage3MicroDroplets() {
        let width: CGFloat = 212
        let midX = width * 0.5
        let early = LiquidRevealPhysics.evaluate(elapsed: 0.40, width: width, height: 38, cornerRadius: 14)
        let mid = LiquidRevealPhysics.evaluate(elapsed: 0.47, width: width, height: 38, cornerRadius: 14)
        let late = LiquidRevealPhysics.evaluate(elapsed: 0.555, width: width, height: 38, cornerRadius: 14)

        for frame in [early, mid, late] {
            #expect(frame.rippleActive)
            #expect(frame.microDroplets.count == 4)
            let d = frame.microDroplets
            // Symmetric outer pair (0, 3) and inner pair (1, 2) around midX
            #expect(abs((midX - d[0].x) - (d[3].x - midX)) < 1e-3)
            #expect(abs(d[0].y - d[3].y) < 1e-3)
            #expect(abs((midX - d[1].x) - (d[2].x - midX)) < 1e-3)
            #expect(abs(d[1].y - d[2].y) < 1e-3)
        }

        // Opacity fades monotonically toward 0
        #expect(early.microDroplets[0].opacity > mid.microDroplets[0].opacity)
        #expect(mid.microDroplets[0].opacity > late.microDroplets[0].opacity)
        #expect(late.microDroplets[0].opacity >= 0)
        #expect(late.microDroplets[0].opacity < 0.1)

        // Outward horizontal spread grows monotonically
        let earlySpread = abs(early.microDroplets[0].x - midX)
        let midSpread = abs(mid.microDroplets[0].x - midX)
        let lateSpread = abs(late.microDroplets[0].x - midX)
        #expect(midSpread > earlySpread)
        #expect(lateSpread > midSpread)
    }

    // MARK: - 5. Analytical dampedOscillator

    @Test("dampedOscillator starts at 0, overshoots subtly (1.0..1.05), and settles by t=0.56")
    func dampedOscillatorStepResponse() {
        #expect(LiquidRevealPhysics.dampedOscillator(t: 0, omega0: 19.5, zeta: 0.78) == 0)

        var maxVal = 0.0
        var t = 0.0
        while t <= 0.56 {
            let v = LiquidRevealPhysics.dampedOscillator(t: t, omega0: 19.5, zeta: 0.78)
            if v > maxVal { maxVal = v }
            t += 0.005
        }
        #expect(maxVal > 1.0 && maxVal < 1.05)

        let settled = LiquidRevealPhysics.dampedOscillator(t: 0.56, omega0: 19.5, zeta: 0.78)
        #expect(abs(settled - 1.0) < 0.005)
    }

    // MARK: - 6. Reduce Motion & completion

    @Test("reducedMotion returns instant settled frame at elapsed == 0")
    func reducedMotionInstantSettled() {
        let frame = LiquidRevealPhysics.evaluate(
            elapsed: 0.0,
            width: 185,
            height: 38,
            cornerRadius: 14,
            reducedMotion: true
        )
        #expect(frame.bloom == 1.0)
        #expect(frame.isFinished == true)
        #expect(frame.dropActive == false)
        #expect(frame.rippleActive == false)
        #expect(frame.microDroplets.isEmpty)

        // Elapsed past totalDuration also settles
        let done = LiquidRevealPhysics.evaluate(
            elapsed: LiquidRevealPhysics.totalDuration,
            width: 185,
            height: 38,
            cornerRadius: 14
        )
        #expect(done.isFinished == true)
        #expect(done.bloom == 1.0)
        #expect(done.microDroplets.isEmpty)
    }

    // MARK: - 7. DeviceDisplayProfile.resolveMetrics

    @Test("DeviceDisplayProfile resolves autoDetect, manual presets, and custom overrides")
    func deviceDisplayProfileResolution() {
        let pro14 = DisplayInfo(
            id: 1, name: "Built-in",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38, auxiliaryLeftWidth: 663.5, auxiliaryRightWidth: 663.5,
            backingScaleFactor: 2.0, isBuiltIn: true
        )
        let pro16 = DisplayInfo(
            id: 2, name: "Built-in 16",
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            visibleFrame: CGRect(x: 0, y: 0, width: 1728, height: 1079),
            safeAreaTop: 38, auxiliaryLeftWidth: 758, auxiliaryRightWidth: 758,
            backingScaleFactor: 2.0, isBuiltIn: true
        )
        let futureScaled = DisplayInfo(
            id: 3, name: "Future Display",
            frame: CGRect(x: 0, y: 0, width: 2048, height: 1280),
            visibleFrame: CGRect(x: 0, y: 0, width: 2048, height: 1228),
            safeAreaTop: 52, auxiliaryLeftWidth: 874, auxiliaryRightWidth: 874,
            backingScaleFactor: 3.0, isBuiltIn: true
        )
        let flat = DisplayInfo(
            id: 4, name: "Studio Display",
            frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1415),
            safeAreaTop: 0, auxiliaryLeftWidth: nil, auxiliaryRightWidth: nil,
            backingScaleFactor: 2.0, isBuiltIn: false
        )

        let m14 = DeviceDisplayProfile.resolveMetrics(
            for: pro14, mode: .autoDetect, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "MacBookPro18,3"
        )
        #expect(m14.hasNotch && m14.notchWidth == 185 && m14.notchHeight == 38)
        #expect(m14.summary.contains("MacBookPro18,3"))
        #expect(m14.summary.contains("185×38"))

        let m16 = DeviceDisplayProfile.resolveMetrics(
            for: pro16, mode: .autoDetect, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "MacBookPro18,2"
        )
        #expect(m16.hasNotch && m16.notchWidth == 212 && m16.notchHeight == 38)

        let mFuture = DeviceDisplayProfile.resolveMetrics(
            for: futureScaled, mode: .autoDetect, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Mac20,1"
        )
        #expect(mFuture.hasNotch && mFuture.notchWidth == 300 && mFuture.notchHeight == 52)
        #expect(abs(mFuture.scaleFactor - (52.0 / 34.0)) < 1e-4)

        let mFlat = DeviceDisplayProfile.resolveMetrics(
            for: flat, mode: .autoDetect, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Mac14,13"
        )
        #expect(!mFlat.hasNotch && mFlat.summary.contains("Floating capsule"))

        // Manual presets
        let p16 = DeviceDisplayProfile.resolveMetrics(
            for: flat, mode: .macBookPro16, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Test"
        )
        #expect(p16.hasNotch && p16.notchWidth == 212 && p16.notchHeight == 38)

        let pAir = DeviceDisplayProfile.resolveMetrics(
            for: flat, mode: .macBookAir13, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Test"
        )
        #expect(pAir.hasNotch && pAir.notchWidth == 185 && pAir.notchHeight == 32)

        let pExt = DeviceDisplayProfile.resolveMetrics(
            for: pro14, mode: .externalMonitor, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 36,
            defaultCornerRadius: 14, defaultFloatingTopInset: 8, modelID: "Test"
        )
        #expect(!pExt.hasNotch && pExt.notchHeight == 36 && pExt.floatingTopInset == 8)

        // Per-display override applied and clamped
        let custom = CustomDisplayMetrics(
            notchWidth: 240, notchHeight: 44, wingPadding: 120, maxWidth: 500, cornerRadius: 40, floatingTopInset: 30
        )
        let overridden = DeviceDisplayProfile.resolveMetrics(
            for: pro14, mode: .autoDetect, override: custom,
            defaultWingPadding: 0, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Test"
        )
        #expect(overridden.notchWidth == 240)
        #expect(overridden.notchHeight == 44)
        #expect(overridden.wingPadding == 80) // clamped
        #expect(overridden.maxWidth == 420)   // clamped
        #expect(overridden.cornerRadius == min(22, 0.45 * 44)) // clamped
        #expect(overridden.floatingTopInset == 20) // clamped
    }

    // MARK: - 8. DisplayResolver.restingCapsuleSize (Blender-safe zero wing)

    @Test("restingCapsuleSize strictly hugs notchWidth when wingPadding is 0")
    func blenderSafeRestingCapsuleSize() {
        let pro14 = DisplayInfo(
            id: 10, name: "Built-in",
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38, auxiliaryLeftWidth: 663.5, auxiliaryRightWidth: 663.5
        )
        let compact = DeviceDisplayProfile.resolveMetrics(
            for: pro14, mode: .autoDetect, override: nil,
            defaultWingPadding: 0, defaultMaxWidth: 260, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Test"
        )
        // Even with extra indicators, wingPadding == 0 strictly prevents spillover into menu bar
        #expect(DisplayResolver.restingCapsuleSize(for: compact, extraIndicatorCount: 0) == CGSize(width: 185, height: 38))
        #expect(DisplayResolver.restingCapsuleSize(for: compact, extraIndicatorCount: 4) == CGSize(width: 185, height: 38))

        // Balanced with wing padding expands up to maxWidth
        let balanced = DeviceDisplayProfile.resolveMetrics(
            for: pro14, mode: .autoDetect, override: nil,
            defaultWingPadding: 24, defaultMaxWidth: 320, defaultCapsuleHeight: 34,
            defaultCornerRadius: 14, defaultFloatingTopInset: 6, modelID: "Test"
        )
        #expect(DisplayResolver.restingCapsuleSize(for: balanced, extraIndicatorCount: 0) == CGSize(width: 233, height: 38))
        #expect(DisplayResolver.restingCapsuleSize(for: balanced, extraIndicatorCount: 3) == CGSize(width: 305, height: 38))
        #expect(DisplayResolver.restingCapsuleSize(for: balanced, extraIndicatorCount: 10) == CGSize(width: 320, height: 38))
    }

    // MARK: - 9. WorkspacePreferences geometry & liquid reveal persistence

    @Test("WorkspacePreferences persists notch geometry, liquid settings, presets, and overrides")
    func workspacePreferencesGeometryAndLiquid() {
        let suiteName = "geom.\(UUID().uuidString)"
        let defaults = makeDefaults(suiteName)
        defer { defaults.removePersistentDomain(forName: "com.dev.NotchIsland.tests.liquid.\(suiteName)") }

        let prefs = WorkspacePreferences(defaults: defaults)
        #expect(prefs.deviceProfilePreset == .autoDetect)
        #expect(prefs.notchSizePreset == .compact)
        #expect(prefs.notchWingPadding == 0)
        #expect(prefs.notchMaxWidth == 320)
        #expect(prefs.capsuleHeight == 34)
        #expect(prefs.capsuleCornerRadius == 14)
        #expect(prefs.floatingTopInset == 6)
        #expect(prefs.liquidRevealEnabled == true)
        #expect(prefs.liquidGlowStyle == .aqua)

        // Size presets
        prefs.applyNotchSizePreset(.balanced)
        #expect(prefs.notchSizePreset == .balanced)
        #expect(prefs.notchWingPadding == 24)
        #expect(prefs.notchMaxWidth == 320)

        // Clamping & manual wing switches preset to .custom
        prefs.setNotchWingPadding(120)
        #expect(prefs.notchWingPadding == 80)
        #expect(prefs.notchSizePreset == .custom)
        prefs.setNotchWingPadding(-10)
        #expect(prefs.notchWingPadding == 0)
        prefs.setNotchWingPadding(18)

        prefs.setNotchMaxWidth(50)
        #expect(prefs.notchMaxWidth == 180)
        prefs.setNotchMaxWidth(900)
        #expect(prefs.notchMaxWidth == 420)
        prefs.setNotchMaxWidth(290)

        prefs.setCapsuleHeight(10)
        #expect(prefs.capsuleHeight == 28)
        prefs.setCapsuleHeight(100)
        #expect(prefs.capsuleHeight == 46)
        prefs.setCapsuleHeight(36)

        prefs.setCapsuleCornerRadius(1)
        #expect(prefs.capsuleCornerRadius == 8)
        prefs.setCapsuleCornerRadius(50)
        #expect(prefs.capsuleCornerRadius == 22)
        prefs.setCapsuleCornerRadius(16)

        prefs.setFloatingTopInset(-4)
        #expect(prefs.floatingTopInset == 0)
        prefs.setFloatingTopInset(50)
        #expect(prefs.floatingTopInset == 20)
        prefs.setFloatingTopInset(10)

        prefs.setDeviceProfilePreset(.macBookPro16)
        prefs.setLiquidRevealEnabled(false)
        prefs.setLiquidGlowStyle(.iceWhite)

        let customOverride = CustomDisplayMetrics(notchWidth: 205, notchHeight: 38, wingPadding: 8)
        prefs.setDisplayOverride(customOverride, for: 42)
        #expect(prefs.override(for: 42) == customOverride)

        // Reload round-trip
        let reloaded = WorkspacePreferences(defaults: defaults)
        #expect(reloaded.deviceProfilePreset == .macBookPro16)
        #expect(reloaded.notchSizePreset == .custom)
        #expect(reloaded.notchWingPadding == 18)
        #expect(reloaded.notchMaxWidth == 290)
        #expect(reloaded.capsuleHeight == 36)
        #expect(reloaded.capsuleCornerRadius == 16)
        #expect(reloaded.floatingTopInset == 10)
        #expect(reloaded.liquidRevealEnabled == false)
        #expect(reloaded.liquidGlowStyle == .iceWhite)
        #expect(reloaded.override(for: 42) == customOverride)

        // Reset specific display override keeps other settings
        reloaded.resetNotchGeometry(for: 42)
        #expect(reloaded.override(for: 42) == nil)
        #expect(reloaded.notchWingPadding == 18)

        // Full geometry reset restores defaults
        reloaded.setDisplayOverride(customOverride, for: 99)
        reloaded.resetNotchGeometry()
        #expect(reloaded.override(for: 99) == nil)
        #expect(reloaded.notchWingPadding == WorkspacePreferences.defaultNotchWingPadding)
        #expect(reloaded.notchMaxWidth == WorkspacePreferences.defaultNotchMaxWidth)
        #expect(reloaded.capsuleHeight == WorkspacePreferences.defaultCapsuleHeight)
        #expect(reloaded.capsuleCornerRadius == WorkspacePreferences.defaultCapsuleCornerRadius)
        #expect(reloaded.floatingTopInset == WorkspacePreferences.defaultFloatingTopInset)
    }
}
