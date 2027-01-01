import AppKit
import Foundation

public enum KnockModifier: String, CaseIterable, Codable, Sendable, Identifiable {
    case option
    case control
    case command
    case shift
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .option: return "Option"
        case .control: return "Control"
        case .command: return "Command"
        case .shift: return "Shift"
        case .off: return "Off"
        }
    }

    public var symbol: String {
        switch self {
        case .option: return "⌥"
        case .control: return "⌃"
        case .command: return "⌘"
        case .shift: return "⇧"
        case .off: return "∅"
        }
    }

    var modifierFlag: NSEvent.ModifierFlags? {
        switch self {
        case .option: return .option
        case .control: return .control
        case .command: return .command
        case .shift: return .shift
        case .off: return nil
        }
    }
}

/// Pure double-tap modifier detector with chord rejection and held-key filtering.
public struct KnockDetector: Sendable {
    private static let relevantMask: NSEvent.ModifierFlags = [.option, .control, .command, .shift, .capsLock]

    private var isTargetDown = false
    private var chorded = false
    private var lastTapReleaseTime: TimeInterval?
    private var lastConfiguredModifier: KnockModifier?

    public init() {}

    public mutating func reset() {
        isTargetDown = false
        chorded = false
        lastTapReleaseTime = nil
    }

    /// Processes a `.flagsChanged` or `.keyDown` event.
    /// Returns `true` only on the release edge of the second clean tap of `modifier`
    /// completed within `maxInterval` seconds of the first tap's release.
    public mutating func process(
        flags: NSEvent.ModifierFlags,
        isKeyDown: Bool,
        timestamp: TimeInterval,
        modifier: KnockModifier,
        maxInterval: TimeInterval = 0.35
    ) -> Bool {
        if lastConfiguredModifier != modifier {
            reset()
            lastConfiguredModifier = modifier
        }

        guard let target = modifier.modifierFlag, maxInterval > 0 else {
            reset()
            return false
        }

        // Any regular key press invalidates an in-progress tap sequence (chorded shortcut).
        if isKeyDown {
            chorded = isTargetDown
            lastTapReleaseTime = nil
            return false
        }

        let active = flags.intersection(Self.relevantMask).subtracting(.capsLock)
        let hasTarget = active.contains(target)
        let hasExtraModifier = !active.subtracting(target).isEmpty

        // Any extra modifier pressed cancels the tap sequence.
        if hasExtraModifier {
            chorded = true
            isTargetDown = hasTarget
            lastTapReleaseTime = nil
            return false
        }

        if hasTarget {
            // Press edge (or repeated flagsChanged while held down — ignore repeat).
            if !isTargetDown {
                isTargetDown = true
                chorded = false
            }
            return false
        }

        // Target modifier is now up.
        guard isTargetDown else {
            // Spurious release event when not pressed.
            return false
        }

        isTargetDown = false
        if chorded {
            chorded = false
            lastTapReleaseTime = nil
            return false
        }

        if let firstRelease = lastTapReleaseTime {
            let delta = timestamp - firstRelease
            if delta >= 0 && delta <= maxInterval {
                lastTapReleaseTime = nil
                return true
            }
        }

        lastTapReleaseTime = timestamp
        return false
    }
}

/// Passive global monitor for double-tapping a modifier key (no event swallowing).
@MainActor
public final class KnockMonitor {
    private var modifier: KnockModifier = .option
    private var enabled = false
    private var detector = KnockDetector()
    private let onKnock: @MainActor () -> Void
    nonisolated(unsafe) private var globalMonitor: Any?

    public init(modifier: KnockModifier = .option, onKnock: @escaping @MainActor () -> Void) {
        self.modifier = modifier
        self.onKnock = onKnock
    }

    deinit {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
    }

    public func setModifier(_ modifier: KnockModifier) {
        guard self.modifier != modifier else { return }
        self.modifier = modifier
        detector.reset()
        if modifier == .off {
            stopMonitor()
        } else if enabled {
            startMonitor()
        }
    }

    public func setEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        if enabled && modifier != .off {
            startMonitor()
        } else {
            stopMonitor()
        }
    }

    public func start() {
        setEnabled(true)
    }

    public func stop() {
        setEnabled(false)
    }

    private func startMonitor() {
        guard globalMonitor == nil else { return }
        detector.reset()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            let flags = event.modifierFlags
            let isKeyDown = event.type == .keyDown
            let timestamp = event.timestamp
            Task { @MainActor [weak self] in
                guard let self, self.enabled, self.modifier != .off else { return }
                if self.detector.process(flags: flags, isKeyDown: isKeyDown, timestamp: timestamp, modifier: self.modifier) {
                    self.onKnock()
                }
            }
        }
    }

    private func stopMonitor() {
        detector.reset()
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
    }
}
