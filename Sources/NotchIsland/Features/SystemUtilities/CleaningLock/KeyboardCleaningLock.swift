import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import SwiftUI

/// Temporarily locks keyboard input via a scoped `CGEventTap` so the user can clean
/// their keyboard without triggering stray keystrokes. Leaves trackpad/pointer input
/// fully usable so the floating **Unlock** button always works, and also supports
/// emergency unlock via `⌘⎋` (Command + Escape) or automatic unlock on system sleep.
///
/// Consumes `0%` idle CPU when unlocked: no event tap, sleep observer, countdown task,
/// or overlay panel exists outside an active cleaning session.
@MainActor
final class KeyboardCleaningLock: ObservableObject {
    nonisolated static let minDurationSeconds = 15
    nonisolated static let maxDurationSeconds = 300
    nonisolated static let escapeKeyCode: Int64 = 53
    static let overlaySize = CGSize(width: 318, height: 68)

    @Published private(set) var isLocked: Bool = false
    @Published private(set) var remainingSeconds: Int = 0
    @Published private(set) var totalDuration: Int = 60
    @Published private(set) var permissionDenied: Bool = false
    @Published var defaultDuration: Int = 60 {
        didSet {
            let clamped = Self.clampedDuration(defaultDuration)
            if clamped != defaultDuration {
                defaultDuration = clamped
            }
        }
    }

    private let trustCheck: () -> Bool
    private let shouldInstallTap: Bool
    private let workspaceCenter: NotificationCenter
    private let overlayState = KeyboardCleaningOverlayState()

    private var countdownTask: Task<Void, Never>?
    nonisolated(unsafe) private var sleepObserver: NSObjectProtocol?
    nonisolated(unsafe) private var eventTap: CFMachPort?
    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?
    nonisolated(unsafe) private var panel: KeyboardCleaningLockPanel?

    init(
        trustCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        installTap: Bool = true
    ) {
        self.trustCheck = trustCheck
        self.shouldInstallTap = installTap
        self.workspaceCenter = NSWorkspace.shared.notificationCenter
    }

    deinit {
        countdownTask?.cancel()
        if let observer = sleepObserver {
            workspaceCenter.removeObserver(observer)
            sleepObserver = nil
        }
        tearDownEventTap()
        let existingPanel = panel
        panel = nil
        if let existingPanel {
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    existingPanel.orderOut(nil)
                }
            } else {
                DispatchQueue.main.async {
                    existingPanel.orderOut(nil)
                }
            }
        }
    }

    nonisolated static func clampedDuration(_ seconds: Int) -> Int {
        min(max(seconds, minDurationSeconds), maxDurationSeconds)
    }

    nonisolated static func isEmergencyUnlockChord(keyCode: Int64, flags: CGEventFlags) -> Bool {
        keyCode == escapeKeyCode && flags.contains(.maskCommand)
    }

    @discardableResult
    func start(duration: Int? = nil) -> Bool {
        guard trustCheck() else {
            unlock()
            permissionDenied = true
            return false
        }

        let seconds = Self.clampedDuration(duration ?? defaultDuration)

        if shouldInstallTap {
            if eventTap == nil {
                guard installEventTap() else {
                    unlock()
                    permissionDenied = true
                    return false
                }
            } else {
                reenableEventTapIfNeeded(force: true)
            }
        }

        permissionDenied = false
        totalDuration = seconds
        remainingSeconds = seconds
        isLocked = true

        overlayState.totalDuration = seconds
        overlayState.remainingSeconds = seconds

        installSleepObserverIfNeeded()
        if shouldInstallTap {
            showOverlay()
        }
        startCountdown()
        return true
    }

    func unlock() {
        countdownTask?.cancel()
        countdownTask = nil

        if let observer = sleepObserver {
            workspaceCenter.removeObserver(observer)
            sleepObserver = nil
        }

        tearDownEventTap()
        hideOverlay()

        overlayState.remainingSeconds = 0
        if remainingSeconds != 0 {
            remainingSeconds = 0
        }
        if isLocked {
            isLocked = false
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Countdown & Sleep Lifecycle

    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    break
                }
                guard !Task.isCancelled, let self, self.isLocked else { break }
                if self.remainingSeconds <= 1 {
                    self.unlock()
                    break
                }
                self.remainingSeconds -= 1
                self.overlayState.remainingSeconds = self.remainingSeconds
            }
        }
    }

    private func installSleepObserverIfNeeded() {
        guard sleepObserver == nil else { return }
        sleepObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.unlock()
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.unlock()
                }
            }
        }
    }

    // MARK: - Event Tap

    private func installEventTap() -> Bool {
        tearDownEventTap()

        let mask: CGEventMask =
            (CGEventMask(1) << CGEventType.keyDown.rawValue) |
            (CGEventMask(1) << CGEventType.keyUp.rawValue) |
            (CGEventMask(1) << CGEventType.flagsChanged.rawValue)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.eventTapCallback,
            userInfo: refcon
        ) else {
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }

        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func reenableEventTapIfNeeded(force: Bool = false) {
        guard force || isLocked, let tap = eventTap, CFMachPortIsValid(tap) else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    nonisolated private func tearDownEventTap() {
        if let tap = eventTap, CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
        }
        runLoopSource = nil
        eventTap = nil
    }

    private nonisolated static let eventTapCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else {
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let controller = Unmanaged<KeyboardCleaningLock>.fromOpaque(refcon).takeUnretainedValue()
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    controller.reenableEventTapIfNeeded()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown || type == .keyUp || type == .flagsChanged else {
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            if KeyboardCleaningLock.isEmergencyUnlockChord(keyCode: keyCode, flags: event.flags) {
                let controller = Unmanaged<KeyboardCleaningLock>.fromOpaque(refcon).takeUnretainedValue()
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        controller.unlock()
                    }
                } else {
                    Task { @MainActor in
                        controller.unlock()
                    }
                }
                return nil
            }
        }

        return nil
    }

    // MARK: - Countdown Overlay Panel

    private func showOverlay() {
        guard NSApp != nil, let screen = NSScreen.main ?? NSScreen.screens.first else {
            return
        }

        let size = Self.overlaySize
        let rawX = (screen.frame.midX - size.width / 2).rounded()
        let minX = screen.frame.minX + 8
        let maxX = max(minX, screen.frame.maxX - size.width - 8)
        let x = min(max(rawX, minX), maxX)
        let topAnchor = min(screen.visibleFrame.maxY, screen.frame.maxY - 32)
        let y = max(screen.visibleFrame.minY + 8, (topAnchor - size.height - 12).rounded())
        let frame = CGRect(x: x, y: y, width: size.width, height: size.height)

        let targetPanel = ensurePanel(frame: frame)
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }
        targetPanel.orderFrontRegardless()
    }

    private func hideOverlay() {
        guard let existing = panel else { return }
        panel = nil
        existing.orderOut(nil)
    }

    private func ensurePanel(frame: CGRect) -> KeyboardCleaningLockPanel {
        if let panel {
            return panel
        }

        let newPanel = KeyboardCleaningLockPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.ignoresMouseEvents = false
        newPanel.isMovable = false
        newPanel.hidesOnDeactivate = false
        newPanel.isReleasedWhenClosed = false
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 4)
        newPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let root = KeyboardCleaningLockOverlayView(state: overlayState) { [weak self] in
            self?.unlock()
        }
        let hostingView = NSHostingView(rootView: root)
        hostingView.frame = CGRect(origin: .zero, size: frame.size)
        hostingView.autoresizingMask = [.width, .height]
        newPanel.contentView = hostingView

        panel = newPanel
        return newPanel
    }
}

private final class KeyboardCleaningLockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class KeyboardCleaningOverlayState: ObservableObject {
    @Published var remainingSeconds: Int = 0
    @Published var totalDuration: Int = 60
}

private struct KeyboardCleaningLockOverlayView: View {
    @ObservedObject var state: KeyboardCleaningOverlayState
    let onUnlock: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var progress: Double {
        guard state.totalDuration > 0 else { return 0 }
        return min(max(Double(state.remainingSeconds) / Double(state.totalDuration), 0), 1)
    }

    private var formattedCountdown: String {
        let minutes = state.remainingSeconds / 60
        let seconds = state.remainingSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.11), lineWidth: 2.6)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        PremiumPalette.amber,
                        style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.25), value: state.remainingSeconds)
                Image(systemName: "keyboard")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(PremiumPalette.pearl)
            }
            .frame(width: 38, height: 38)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Keyboard Locked")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(formattedCountdown)
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.amber)
                    Text("· ⌘⎋ to unlock")
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button(action: onUnlock) {
                Text("Unlock")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(PremiumPalette.rimTop, lineWidth: 0.6)
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Unlock keyboard")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ObsidianTitaniumSurface(
                tint: PremiumPalette.amber,
                tintStrength: 0.14,
                cornerRadius: 22,
                lineWidth: 0.7
            )
        )
    }
}
