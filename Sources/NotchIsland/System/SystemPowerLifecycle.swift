import AppKit
import Foundation

@MainActor
final class SystemPowerLifecycle {
    enum Event: Sendable {
        case willSleep
        case didWake
        case screensDidSleep
        case screensDidWake
        case screenLocked
        case screenUnlocked
        case sessionResignedActive
        case sessionBecameActive
    }

    static let screenIsLockedNotification = Notification.Name("com.apple.screenIsLocked")
    static let screenIsUnlockedNotification = Notification.Name("com.apple.screenIsUnlocked")

    private(set) var isSystemAsleep = false
    private(set) var areScreensAsleep = false
    private(set) var isScreenLocked = false
    private(set) var isSessionInactive = false

    var isSuspended: Bool {
        isSystemAsleep || areScreensAsleep || isScreenLocked || isSessionInactive
    }

    private let onChange: (@MainActor (Bool) -> Void)?
    private let workspaceCenter: NotificationCenter
    private let distributedCenter: NotificationCenter
    nonisolated(unsafe) private var workspaceTokens: [NSObjectProtocol] = []
    nonisolated(unsafe) private var distributedTokens: [NSObjectProtocol] = []

    init(
        workspaceCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        distributedCenter: NotificationCenter = DistributedNotificationCenter.default(),
        onChange: (@MainActor (Bool) -> Void)? = nil
    ) {
        self.workspaceCenter = workspaceCenter
        self.distributedCenter = distributedCenter
        self.onChange = onChange

        let workspaceEvents: [(Notification.Name, Event)] = [
            (NSWorkspace.willSleepNotification, .willSleep),
            (NSWorkspace.didWakeNotification, .didWake),
            (NSWorkspace.screensDidSleepNotification, .screensDidSleep),
            (NSWorkspace.screensDidWakeNotification, .screensDidWake),
            (NSWorkspace.sessionDidResignActiveNotification, .sessionResignedActive),
            (NSWorkspace.sessionDidBecomeActiveNotification, .sessionBecameActive)
        ]
        for (name, event) in workspaceEvents {
            workspaceTokens.append(observe(name, on: workspaceCenter, event: event))
        }

        let distributedEvents: [(Notification.Name, Event)] = [
            (Self.screenIsLockedNotification, .screenLocked),
            (Self.screenIsUnlockedNotification, .screenUnlocked)
        ]
        for (name, event) in distributedEvents {
            distributedTokens.append(observe(name, on: distributedCenter, event: event))
        }
    }

    deinit {
        for token in workspaceTokens {
            workspaceCenter.removeObserver(token)
        }
        for token in distributedTokens {
            distributedCenter.removeObserver(token)
        }
    }

    func handle(_ event: Event) {
        let wasSuspended = isSuspended
        switch event {
        case .willSleep: isSystemAsleep = true
        case .didWake: isSystemAsleep = false
        case .screensDidSleep: areScreensAsleep = true
        case .screensDidWake: areScreensAsleep = false
        case .screenLocked: isScreenLocked = true
        case .screenUnlocked: isScreenLocked = false
        case .sessionResignedActive: isSessionInactive = true
        case .sessionBecameActive: isSessionInactive = false
        }
        let nowSuspended = isSuspended
        if nowSuspended != wasSuspended {
            onChange?(nowSuspended)
        }
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter, event: Event) -> NSObjectProtocol {
        center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handle(event)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.handle(event)
                }
            }
        }
    }
}
