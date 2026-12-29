import AppKit
import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct PowerLifecycleTests {
    @Test func sleepWakeTransitions() {
        var transitions: [Bool] = []
        let lifecycle = SystemPowerLifecycle(
            workspaceCenter: NotificationCenter(),
            distributedCenter: NotificationCenter()
        ) { transitions.append($0) }

        #expect(!lifecycle.isSuspended)
        lifecycle.handle(.willSleep)
        #expect(lifecycle.isSuspended && lifecycle.isSystemAsleep)
        lifecycle.handle(.didWake)
        #expect(!lifecycle.isSuspended && !lifecycle.isSystemAsleep)
        #expect(transitions == [true, false])
    }

    @Test func screenSleepWakeTransitions() {
        var transitions: [Bool] = []
        let lifecycle = SystemPowerLifecycle(
            workspaceCenter: NotificationCenter(),
            distributedCenter: NotificationCenter()
        ) { transitions.append($0) }

        lifecycle.handle(.screensDidSleep)
        #expect(lifecycle.isSuspended && lifecycle.areScreensAsleep)
        lifecycle.handle(.screensDidWake)
        #expect(!lifecycle.isSuspended && !lifecycle.areScreensAsleep)
        #expect(transitions == [true, false])
    }

    @Test func lockUnlockTransitions() {
        var transitions: [Bool] = []
        let lifecycle = SystemPowerLifecycle(
            workspaceCenter: NotificationCenter(),
            distributedCenter: NotificationCenter()
        ) { transitions.append($0) }

        lifecycle.handle(.screenLocked)
        #expect(lifecycle.isSuspended && lifecycle.isScreenLocked)
        lifecycle.handle(.screenUnlocked)
        #expect(!lifecycle.isSuspended && !lifecycle.isScreenLocked)
        #expect(transitions == [true, false])
    }

    @Test func overlappingEventsStaySuspendedUntilAllClear() {
        var transitions: [Bool] = []
        let lifecycle = SystemPowerLifecycle(
            workspaceCenter: NotificationCenter(),
            distributedCenter: NotificationCenter()
        ) { transitions.append($0) }

        lifecycle.handle(.willSleep)
        lifecycle.handle(.screensDidSleep)
        lifecycle.handle(.screenLocked)
        #expect(lifecycle.isSuspended)
        #expect(transitions == [true])

        lifecycle.handle(.didWake)
        #expect(lifecycle.isSuspended)
        #expect(transitions == [true])

        lifecycle.handle(.screensDidWake)
        #expect(lifecycle.isSuspended)
        #expect(transitions == [true])

        lifecycle.handle(.screenUnlocked)
        #expect(!lifecycle.isSuspended)
        #expect(transitions == [true, false])

        lifecycle.handle(.screensDidSleep)
        lifecycle.handle(.screenLocked)
        lifecycle.handle(.screenUnlocked)
        #expect(lifecycle.isSuspended)
        lifecycle.handle(.screensDidWake)
        #expect(!lifecycle.isSuspended)
        #expect(transitions == [true, false, true, false])
    }

    @Test func idempotentTransitionsFireCallbackOnlyOnChanges() {
        var transitions: [Bool] = []
        let lifecycle = SystemPowerLifecycle(
            workspaceCenter: NotificationCenter(),
            distributedCenter: NotificationCenter()
        ) { transitions.append($0) }

        lifecycle.handle(.didWake)
        lifecycle.handle(.screensDidWake)
        lifecycle.handle(.screenUnlocked)
        #expect(transitions.isEmpty)

        lifecycle.handle(.willSleep)
        lifecycle.handle(.willSleep)
        lifecycle.handle(.screensDidSleep)
        lifecycle.handle(.screensDidSleep)
        lifecycle.handle(.screenLocked)
        lifecycle.handle(.screenLocked)
        #expect(transitions == [true])

        lifecycle.handle(.didWake)
        lifecycle.handle(.didWake)
        lifecycle.handle(.screensDidWake)
        lifecycle.handle(.screensDidWake)
        lifecycle.handle(.screenUnlocked)
        lifecycle.handle(.screenUnlocked)
        #expect(transitions == [true, false])
    }

    @Test func notificationObserversFireAndTeardownOnDeinit() {
        let workspaceCenter = NotificationCenter()
        let distributedCenter = NotificationCenter()
        var transitions: [Bool] = []

        do {
            let lifecycle = SystemPowerLifecycle(
                workspaceCenter: workspaceCenter,
                distributedCenter: distributedCenter
            ) { transitions.append($0) }

            workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            #expect(lifecycle.isSuspended)
            distributedCenter.post(name: SystemPowerLifecycle.screenIsLockedNotification, object: nil)
            workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            #expect(lifecycle.isSuspended)
            workspaceCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            workspaceCenter.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
            #expect(lifecycle.isSuspended)
            distributedCenter.post(name: SystemPowerLifecycle.screenIsUnlockedNotification, object: nil)
            #expect(!lifecycle.isSuspended)
            #expect(transitions == [true, false])
        }

        workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        distributedCenter.post(name: SystemPowerLifecycle.screenIsLockedNotification, object: nil)
        #expect(transitions == [true, false])
    }

    @Test func sessionActivityResignBecomeOverlapsWithSleepAndLock() {
        let workspaceCenter = NotificationCenter()
        let distributedCenter = NotificationCenter()
        var transitions: [Bool] = []

        do {
            let lifecycle = SystemPowerLifecycle(
                workspaceCenter: workspaceCenter,
                distributedCenter: distributedCenter
            ) { transitions.append($0) }

            workspaceCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
            #expect(lifecycle.isSuspended && lifecycle.isSessionInactive)
            #expect(transitions == [true])

            workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            distributedCenter.post(name: SystemPowerLifecycle.screenIsLockedNotification, object: nil)
            #expect(lifecycle.isSuspended && lifecycle.isSystemAsleep && lifecycle.isScreenLocked && lifecycle.isSessionInactive)
            #expect(transitions == [true])

            workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            distributedCenter.post(name: SystemPowerLifecycle.screenIsUnlockedNotification, object: nil)
            #expect(lifecycle.isSuspended && lifecycle.isSessionInactive)
            #expect(transitions == [true])

            workspaceCenter.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
            #expect(!lifecycle.isSuspended && !lifecycle.isSessionInactive)
            #expect(transitions == [true, false])

            // Also verify reverse order: session resumes while sleep/lock still active.
            workspaceCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
            workspaceCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
            distributedCenter.post(name: SystemPowerLifecycle.screenIsLockedNotification, object: nil)
            workspaceCenter.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
            #expect(lifecycle.isSuspended && !lifecycle.isSessionInactive)
            workspaceCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
            #expect(lifecycle.isSuspended && lifecycle.isScreenLocked)
            distributedCenter.post(name: SystemPowerLifecycle.screenIsUnlockedNotification, object: nil)
            #expect(!lifecycle.isSuspended)
            #expect(transitions == [true, false, true, false])
        }

        workspaceCenter.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        #expect(transitions == [true, false, true, false])
    }

    @Test func remoteArtworkClearsWhenEmptyAndCapsNonMusicSize() throws {
        let media = MediaRemoteController(observeSystem: false)
        let image = NSImage(size: CGSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        let artData = try #require(image.tiffRepresentation)

        media.handleMediaRemoteUpdate(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Podcast",
                "kMRMediaRemoteNowPlayingInfoArtworkData": artData
            ]
        )
        #expect(media.remoteArt == artData)
        #expect(media.remoteArtID == "com.apple.Safari")
        #expect(media.state.artwork != nil)

        media.handleMediaRemoteUpdate(
            bundleID: "",
            appName: "",
            playing: false,
            info: [:]
        )
        #expect(media.state.sourceBundleID.isEmpty)
        #expect(media.remoteArt == nil)
        #expect(media.remoteArtID.isEmpty)

        let oversized = Data(count: MediaRemoteController.maxRemoteArtworkBytes + 1)
        media.handleMediaRemoteUpdate(
            bundleID: "com.apple.Safari",
            appName: "Safari",
            playing: true,
            info: [
                "kMRMediaRemoteNowPlayingInfoTitle": "Oversized",
                "kMRMediaRemoteNowPlayingInfoArtworkData": oversized
            ]
        )
        #expect(media.state.title == "Oversized")
        #expect(media.state.artwork == nil)
        #expect(media.remoteArt == nil)
        #expect(media.remoteArtID.isEmpty)
    }
}
