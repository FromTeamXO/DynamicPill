import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

struct KeystrokeEvent: Identifiable, Equatable, Sendable {
    let id: UUID
    let label: String
    let isChord: Bool
    let timestamp: Date

    init(
        id: UUID = UUID(),
        label: String,
        isChord: Bool,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.label = label
        self.isChord = isChord
        self.timestamp = timestamp
    }
}

/// Opt-in keystroke HUD controller for demos and screencasts.
/// Off by default, never prompts via `AXIsProcessTrustedWithOptions`, drops all input when
/// Secure Event Input is active, and keeps 0% idle CPU when disabled or idle.
@MainActor
final class KeystrokeHUDController: ObservableObject {
    nonisolated static let enabledDefaultsKey = "keystrokeHUD.enabled"
    nonisolated static let maxVisibleKeys = 5
    nonisolated static let autoHideSeconds: TimeInterval = 1.4

    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var isSecureInputActive: Bool = false
    @Published private(set) var recentKeys: [KeystrokeEvent] = []
    @Published private(set) var permissionDenied: Bool = false
    @Published var showPlainCharacters: Bool = false

    private let defaults: UserDefaults?
    private let secureInputCheck: () -> Bool
    private let trustCheck: () -> Bool
    private let installMonitors: Bool

    nonisolated(unsafe) private var globalMonitor: Any?
    nonisolated(unsafe) private var localMonitor: Any?
    nonisolated(unsafe) private var sleepObserver: NSObjectProtocol?
    nonisolated(unsafe) private var autoHideTask: Task<Void, Never>?

    init(
        defaults: UserDefaults? = .standard,
        secureInputCheck: @escaping () -> Bool = { IsSecureEventInputEnabled() },
        trustCheck: @escaping () -> Bool = { AXIsProcessTrusted() },
        installMonitors: Bool = true
    ) {
        self.defaults = defaults
        self.secureInputCheck = secureInputCheck
        self.trustCheck = trustCheck
        self.installMonitors = installMonitors
    }

    deinit {
        autoHideTask?.cancel()
        autoHideTask = nil
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
        let gMon = globalMonitor
        let lMon = localMonitor
        globalMonitor = nil
        localMonitor = nil
        guard gMon != nil || lMon != nil else { return }
        if Thread.isMainThread {
            if let gMon { NSEvent.removeMonitor(gMon) }
            if let lMon { NSEvent.removeMonitor(lMon) }
        } else {
            let box = MonitorCleanupBox(global: gMon, local: lMon)
            DispatchQueue.main.async {
                if let global = box.global { NSEvent.removeMonitor(global) }
                if let local = box.local { NSEvent.removeMonitor(local) }
            }
        }
    }

    private struct MonitorCleanupBox: @unchecked Sendable {
        let global: Any?
        let local: Any?
    }

    // MARK: - Formatting

    nonisolated static func formatKey(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags,
        showPlainCharacters: Bool = false
    ) -> String? {
        let relevant = modifiers.intersection([.control, .option, .shift, .command])
        let hasChordModifier = relevant.contains(.control) || relevant.contains(.option) || relevant.contains(.command)

        let special = specialKeyLabel(for: keyCode)
        let keyLabel: String
        if let special {
            keyLabel = special
        } else {
            guard hasChordModifier || showPlainCharacters else {
                return nil
            }
            guard let raw = charactersIgnoringModifiers, !raw.isEmpty else {
                return nil
            }
            let isControlOnly = raw.unicodeScalars.allSatisfy { $0.value < 0x20 || $0.value == 0x7F }
            guard !isControlOnly else {
                return nil
            }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return nil
            }
            keyLabel = trimmed.count == 1 ? trimmed.uppercased() : trimmed
        }

        var prefix = ""
        if relevant.contains(.control) { prefix.append("⌃") }
        if relevant.contains(.option) { prefix.append("⌥") }
        if relevant.contains(.shift) { prefix.append("⇧") }
        if relevant.contains(.command) { prefix.append("⌘") }

        return prefix + keyLabel
    }

    nonisolated private static func specialKeyLabel(for keyCode: UInt16) -> String? {
        switch keyCode {
        case 36, 76: return "↩"
        case 48: return "Tab"
        case 49: return "␣"
        case 51: return "⌫"
        case 117: return "⌦"
        case 53: return "⎋"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "⇞"
        case 121: return "⇟"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return nil
        }
    }

    // MARK: - Controls

    func setEnabled(_ enabled: Bool) {
        if !enabled {
            stop()
            defaults?.set(false, forKey: Self.enabledDefaultsKey)
            return
        }

        guard trustCheck() else {
            permissionDenied = true
            isEnabled = false
            defaults?.set(false, forKey: Self.enabledDefaultsKey)
            tearDownMonitors()
            clearRecentKeys()
            return
        }

        permissionDenied = false
        guard !isEnabled else { return }
        isEnabled = true
        isSecureInputActive = secureInputCheck()
        defaults?.set(true, forKey: Self.enabledDefaultsKey)
        if installMonitors {
            startMonitors()
            installSleepObserverIfNeeded()
        }
    }

    func recordKey(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?,
        modifiers: NSEvent.ModifierFlags
    ) {
        if secureInputCheck() {
            isSecureInputActive = true
            clearRecentKeys()
            return
        }

        if isSecureInputActive {
            isSecureInputActive = false
        }

        guard let label = Self.formatKey(
            keyCode: keyCode,
            charactersIgnoringModifiers: charactersIgnoringModifiers,
            modifiers: modifiers,
            showPlainCharacters: showPlainCharacters
        ) else {
            return
        }

        let isChord = modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option)
        let event = KeystrokeEvent(label: label, isChord: isChord)
        recentKeys.append(event)
        if recentKeys.count > Self.maxVisibleKeys {
            recentKeys.removeFirst(recentKeys.count - Self.maxVisibleKeys)
        }
        scheduleAutoHide()
    }

    func stop() {
        isEnabled = false
        isSecureInputActive = false
        removeSleepObserver()
        tearDownMonitors()
        clearRecentKeys()
    }

    /// Tears down monitors and clears transient keys across sleep without disabling `isEnabled`.
    func pauseForSleep() {
        isSecureInputActive = false
        tearDownMonitors()
        clearRecentKeys()
    }

    /// Reinstalls monitors after wake when `isEnabled` remains true and Accessibility is trusted.
    func resumeAfterWake() {
        guard isEnabled else { return }
        guard trustCheck() else {
            permissionDenied = true
            isEnabled = false
            defaults?.set(false, forKey: Self.enabledDefaultsKey)
            removeSleepObserver()
            tearDownMonitors()
            clearRecentKeys()
            return
        }
        permissionDenied = false
        isSecureInputActive = secureInputCheck()
        if installMonitors {
            startMonitors()
            installSleepObserverIfNeeded()
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Private Monitoring & Auto-Hide

    private func scheduleAutoHide() {
        autoHideTask?.cancel()
        let delay = Self.autoHideSeconds
        autoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.recentKeys = []
            self.autoHideTask = nil
        }
    }

    private func clearRecentKeys() {
        autoHideTask?.cancel()
        autoHideTask = nil
        if !recentKeys.isEmpty {
            recentKeys = []
        }
    }

    private func startMonitors() {
        guard globalMonitor == nil, localMonitor == nil else { return }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let chars = event.charactersIgnoringModifiers
            let flags = event.modifierFlags
            Task { @MainActor [weak self] in
                guard let self, self.isEnabled else { return }
                self.recordKey(keyCode: code, charactersIgnoringModifiers: chars, modifiers: flags)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let code = event.keyCode
            let chars = event.charactersIgnoringModifiers
            let flags = event.modifierFlags
            MainActor.assumeIsolated {
                guard let self, self.isEnabled else { return }
                self.recordKey(keyCode: code, charactersIgnoringModifiers: chars, modifiers: flags)
            }
            return event
        }
    }

    private func tearDownMonitors() {
        if let gMon = globalMonitor {
            NSEvent.removeMonitor(gMon)
            globalMonitor = nil
        }
        if let lMon = localMonitor {
            NSEvent.removeMonitor(lMon)
            localMonitor = nil
        }
    }

    private func installSleepObserverIfNeeded() {
        guard sleepObserver == nil else { return }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pauseForSleep()
            }
        }
    }

    private func removeSleepObserver() {
        guard let sleepObserver else { return }
        NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        self.sleepObserver = nil
    }
}
