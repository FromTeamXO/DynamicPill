import AppKit
import ApplicationServices
import Combine
import Foundation

enum ClockCommand: Sendable, Equatable {
    case start(Int)
    case pause
    case resume
    case reset

    var input: String {
        switch self {
        case .start(let minutes): return String(minutes)
        case .pause: return "pause"
        case .resume: return "resume"
        case .reset: return "reset"
        }
    }

    func confirmed(_ reading: ClockReading?) -> Bool {
        let timer = reading?.stopwatch == true ? nil : reading
        switch self {
        case .start(let minutes): return timer?.paused == false && timer?.duration == Double(minutes * 60)
        case .pause: return timer?.paused == true
        case .resume: return timer?.paused == false
        case .reset: return timer == nil
        }
    }

    enum Result: Sendable { case missing, needsAccessibility, sent, failed }
    static let name = "Clock Minutes"
    private static func run(_ arguments: [String]) throws -> (Bool, String) {
        let output = try ProcessRunner.run(
            "/usr/bin/shortcuts",
            arguments: arguments,
            timeout: 10,
            maxOutputBytes: 1 * 1024 * 1024
        )
        return (output.exitCode == 0, String(decoding: output.stdout, as: UTF8.self))
    }

    var shortcutCandidates: [String] {
        switch self {
        case .start: return [Self.name]
        case .pause: return ["Clock Pause", "Pause Timer"]
        case .resume: return ["Clock Resume", "Resume Timer"]
        case .reset: return ["Clock Reset", "Cancel Timer", "Stop Timer"]
        }
    }

    func runAvailableShortcut() -> Result? {
        guard case .start = self else {
            guard let installed = try? Self.run(["list"]), installed.0 else { return nil }
            let names = Set(installed.1.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
            guard let match = shortcutCandidates.first(where: { names.contains($0) }) else { return nil }
            return (try? Self.run(["run", match]).0) == true ? .sent : .failed
        }
        return send()
    }

    func send() -> Result {
        do {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".txt")
            defer { try? FileManager.default.removeItem(at: file) }
            try input.write(to: file, atomically: true, encoding: .utf8)
            if try Self.run(["run", Self.name, "-i", file.path]).0 { return .sent }
            let list = try Self.run(["list"])
            if list.0 && !list.1.components(separatedBy: .newlines).contains(Self.name) { return .missing }
        } catch {}
        return .failed
    }

    @MainActor
    func sendAsync() async -> Result {
        if case .start = self {
            return await Task.detached(priority: .userInitiated) { self.send() }.value
        }
        let shortcut = Task.detached(priority: .userInitiated) { self.runAvailableShortcut() }
        if let shortcutResult = await shortcut.value {
            return shortcutResult
        }
        return await ClockAppBridge.perform(self)
    }
}

struct ClockLocalizedLabels: Sendable, Equatable {
    let timerTabs: [String]
    let pauseTokens: Set<String>
    let resumeTokens: Set<String>

    private static let missingSentinel = "__NOTCH_ISLAND_MISSING_LOCALIZATION__"

    static func load(from clockURL: URL = URL(fileURLWithPath: "/System/Applications/Clock.app")) -> ClockLocalizedLabels {
        load(bundle: Bundle(url: clockURL))
    }

    static func load(bundle: Bundle?) -> ClockLocalizedLabels {
        func localized(_ key: String) -> String? {
            guard let value = bundle?.localizedString(forKey: key, value: missingSentinel, table: nil),
                  !value.isEmpty,
                  value != missingSentinel else {
                return nil
            }
            return value
        }
        return fromResolvedStrings(
            timersTab: localized("TIMERS"),
            timerTab: localized("TIMER"),
            pauseLabel: localized("PAUSE_TIMER"),
            resumeLabel: localized("RESUME_TIMER")
        )
    }

    static func fromResolvedStrings(
        timersTab: String?,
        timerTab: String?,
        pauseLabel: String?,
        resumeLabel: String?
    ) -> ClockLocalizedLabels {
        var tabs: [String] = []
        for candidate in [timersTab, timerTab, "Timers", "Timer"] {
            guard let candidate, !candidate.isEmpty, !tabs.contains(candidate) else { continue }
            tabs.append(candidate)
        }
        let rawPause = tokens(from: pauseLabel)
        let rawResume = tokens(from: resumeLabel)
        let shared = rawPause.intersection(rawResume)
        let pause = rawPause.subtracting(shared).union(["pause"])
        let resume = rawResume.subtracting(shared).union(["resume"])
        return ClockLocalizedLabels(timerTabs: tabs, pauseTokens: pause, resumeTokens: resume)
    }

    static func tokens(from text: String?) -> Set<String> {
        guard let text else { return [] }
        return Set(
            text.lowercased()
                .split(whereSeparator: { !$0.isLetter })
                .map(String.init)
                .filter { !$0.isEmpty }
        )
    }

    func isAlreadySatisfied(command: ClockCommand, labelText: String) -> Bool {
        let labelTokens = Self.tokens(from: labelText)
        let hasPause = !labelTokens.isDisjoint(with: pauseTokens)
        let hasResume = !labelTokens.isDisjoint(with: resumeTokens)
        switch command {
        case .pause:
            return hasResume && !hasPause
        case .resume:
            return hasPause && !hasResume
        case .reset, .start:
            return false
        }
    }
}

private enum ClockAXClient {
    private static let queue = DispatchQueue(label: "NotchIsland.ClockAX", qos: .userInitiated)
    private static let messagingTimeout: Float = 0.5

    enum ProbeOutcome: Sendable, Equatable {
        case waiting
        case tabSelected
        case alreadySatisfied
        case pressed
        case failed
    }

    static func hasWindow(pid: pid_t) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                let appAX = applicationElement(pid: pid)
                continuation.resume(returning: !windows(of: appAX).isEmpty)
            }
        }
    }

    static func setHidden(pid: pid_t) async {
        await withCheckedContinuation { continuation in
            queue.async {
                let appAX = applicationElement(pid: pid)
                AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanTrue)
                continuation.resume()
            }
        }
    }

    static func closeFirstWindow(pid: pid_t) async {
        await withCheckedContinuation { continuation in
            queue.async {
                let appAX = applicationElement(pid: pid)
                if let window = windows(of: appAX).first {
                    closeWindow(window)
                }
                continuation.resume()
            }
        }
    }

    static func probeOrAct(
        pid: pid_t,
        command: ClockCommand,
        selectedTab: Bool,
        labels: ClockLocalizedLabels
    ) async -> ProbeOutcome {
        await withCheckedContinuation { continuation in
            queue.async {
                let appAX = applicationElement(pid: pid)
                guard let window = windows(of: appAX).first else {
                    continuation.resume(returning: .waiting)
                    return
                }
                if let cancelButton = findButton(in: window, identifier: "CancelButton"),
                   let pauseResumeButton = findButton(in: window, identifier: "PauseResumeButton"),
                   isEnabled(cancelButton),
                   command == .reset || isEnabled(pauseResumeButton) {
                    let labelText = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
                        .compactMap { stringAttribute(pauseResumeButton, $0 as CFString) }
                        .joined(separator: " ")
                    let targetButton: AXUIElement
                    switch command {
                    case .pause, .resume:
                        if labels.isAlreadySatisfied(command: command, labelText: labelText) {
                            continuation.resume(returning: .alreadySatisfied)
                            return
                        }
                        targetButton = pauseResumeButton
                    case .reset:
                        targetButton = cancelButton
                    case .start:
                        continuation.resume(returning: .failed)
                        return
                    }
                    configureTimeout(targetButton)
                    let status = AXUIElementPerformAction(targetButton, kAXPressAction as CFString)
                    continuation.resume(returning: status == .success ? .pressed : .failed)
                    return
                }
                if !selectedTab {
                    for tabName in labels.timerTabs {
                        if let tab = findRadioButton(in: window, description: tabName) {
                            configureTimeout(tab)
                            if AXUIElementPerformAction(tab, kAXPressAction as CFString) == .success {
                                continuation.resume(returning: .tabSelected)
                                return
                            }
                            break
                        }
                    }
                }
                continuation.resume(returning: .waiting)
            }
        }
    }

    private static func applicationElement(pid: pid_t) -> AXUIElement {
        configureTimeout(AXUIElementCreateApplication(pid))
    }

    @discardableResult
    private static func configureTimeout(_ element: AXUIElement) -> AXUIElement {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return element
    }

    private static func windows(of app: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.map(configureTimeout)
    }

    private static func closeWindow(_ window: AXUIElement) {
        var closeButton: AnyObject?
        if AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &closeButton) == .success,
           let button = closeButton,
           CFGetTypeID(button) == AXUIElementGetTypeID() {
            let axButton = configureTimeout(button as! AXUIElement)
            AXUIElementPerformAction(axButton, kAXPressAction as CFString)
        }
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list.map(configureTimeout)
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private static func isEnabled(_ element: AXUIElement) -> Bool {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &value) == .success,
              let enabled = value as? Bool else { return false }
        return enabled
    }

    private static func findButton(in root: AXUIElement, identifier: String, depth: Int = 0) -> AXUIElement? {
        guard depth < 24 else { return nil }
        configureTimeout(root)
        if stringAttribute(root, kAXRoleAttribute as CFString) == kAXButtonRole as String,
           stringAttribute(root, kAXIdentifierAttribute as CFString) == identifier {
            return root
        }
        for child in children(of: root) {
            if let match = findButton(in: child, identifier: identifier, depth: depth + 1) { return match }
        }
        return nil
    }

    private static func findRadioButton(in root: AXUIElement, description: String, depth: Int = 0) -> AXUIElement? {
        guard depth < 24 else { return nil }
        configureTimeout(root)
        if stringAttribute(root, kAXRoleAttribute as CFString) == kAXRadioButtonRole as String,
           stringAttribute(root, kAXDescriptionAttribute as CFString) == description {
            return root
        }
        for child in children(of: root) {
            if let match = findRadioButton(in: child, description: description, depth: depth + 1) { return match }
        }
        return nil
    }
}

@MainActor
private enum ClockAppBridge {
    private static var didPromptAccessibility = false

    static func perform(_ command: ClockCommand) async -> ClockCommand.Result {
        guard AXIsProcessTrusted() else {
            if !didPromptAccessibility {
                didPromptAccessibility = true
                let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                AXIsProcessTrustedWithOptions(options)
            }
            return .needsAccessibility
        }

        let previousApp = NSWorkspace.shared.frontmostApplication
        let clockBundleID = "com.apple.clock"
        let clockURL = URL(fileURLWithPath: "/System/Applications/Clock.app")
        let labels = ClockLocalizedLabels.load(from: clockURL)

        var clockApp = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == clockBundleID }
        let hadWindow: Bool
        if let existing = clockApp {
            hadWindow = await ClockAXClient.hasWindow(pid: existing.processIdentifier)
        } else {
            hadWindow = false
        }

        if !hadWindow {
            let hiddenConfig = NSWorkspace.OpenConfiguration()
            hiddenConfig.activates = false
            hiddenConfig.hides = true
            clockApp = try? await NSWorkspace.shared.openApplication(at: clockURL, configuration: hiddenConfig)
            if let app = clockApp {
                let pid = app.processIdentifier
                await ClockAXClient.setHidden(pid: pid)
                for _ in 0..<40 {
                    if await ClockAXClient.hasWindow(pid: pid) { break }
                    try? await Task.sleep(for: .milliseconds(40))
                }
                if !(await ClockAXClient.hasWindow(pid: pid)), let timerURL = URL(string: "clock-timer://") {
                    _ = try? await NSWorkspace.shared.open(timerURL, configuration: hiddenConfig)
                    await ClockAXClient.setHidden(pid: pid)
                    for _ in 0..<40 {
                        if await ClockAXClient.hasWindow(pid: pid) { break }
                        try? await Task.sleep(for: .milliseconds(40))
                    }
                }
            }
        }

        guard let clockApp else { return .failed }
        let pid = clockApp.processIdentifier
        if !hadWindow {
            await ClockAXClient.setHidden(pid: pid)
        }

        guard await ClockAXClient.hasWindow(pid: pid) else {
            restoreFocusIfNeeded(previousApp: previousApp, clockBundleID: clockBundleID)
            return .failed
        }

        let result = await pressButton(
            command: command,
            clockApp: clockApp,
            hadWindow: hadWindow,
            labels: labels
        )
        if !hadWindow {
            await ClockAXClient.closeFirstWindow(pid: pid)
        }
        restoreFocusIfNeeded(previousApp: previousApp, clockBundleID: clockBundleID)
        return result
    }

    private static func pressButton(
        command: ClockCommand,
        clockApp: NSRunningApplication,
        hadWindow: Bool,
        labels: ClockLocalizedLabels
    ) async -> ClockCommand.Result {
        let pid = clockApp.processIdentifier
        // Clock can expose disabled placeholders until its timer list finishes loading.
        var selectedTab = false
        for attempt in 0..<30 {
            // Some versions of Clock don't populate their controls while hidden.
            // Reveal only a window we opened, and only before any button press.
            if attempt == 12 && !hadWindow {
                clockApp.unhide()
                selectedTab = false
            }
            let outcome = await ClockAXClient.probeOrAct(
                pid: pid,
                command: command,
                selectedTab: selectedTab,
                labels: labels
            )
            switch outcome {
            case .alreadySatisfied:
                return .sent
            case .pressed:
                try? await Task.sleep(for: .milliseconds(350))
                return .sent
            case .failed:
                return .failed
            case .tabSelected:
                selectedTab = true
                try? await Task.sleep(for: .milliseconds(70))
            case .waiting:
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
        return .failed
    }

    private static func restoreFocusIfNeeded(previousApp: NSRunningApplication?, clockBundleID: String) {
        if let previousApp,
           previousApp.bundleIdentifier != clockBundleID,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == clockBundleID {
            previousApp.activate()
        }
    }
}

@MainActor final class ClockControls: ObservableObject {
    @Published var minutes = 25
    @Published var busy = false
    @Published var activeCommand: ClockCommand?
    @Published var message: String?
    @Published var needsShortcut = false
    @Published var needsAccessibility = false

    private let deliver: @MainActor (ClockCommand) async -> ClockCommand.Result

    init(deliver: @escaping @MainActor (ClockCommand) async -> ClockCommand.Result = { await $0.sendAsync() }) {
        self.deliver = deliver
    }

    func perform(_ command: ClockCommand, clock: ClockActivity) {
        guard !command.confirmed(clock.current) else { return }
        guard !busy else { return }
        busy = true
        activeCommand = command
        message = nil
        needsShortcut = false
        needsAccessibility = false
        Task {
            defer {
                busy = false
                activeCommand = nil
            }
            let result = await deliver(command)
            switch result {
            case .missing:
                needsShortcut = true
                message = "Add Clock Minutes in Shortcuts, then try again."
            case .needsAccessibility:
                needsAccessibility = true
                message = "Allow Accessibility for Dynamic Pill in System Settings (or add Pause Timer / Cancel Timer shortcuts)."
            case .failed, .sent:
                // A timeout can follow a successful press. Never retry a toggle.
                if await clock.waitForConfirmation(command, attempts: result == .sent ? 70 : 16) { return }
                switch command {
                case .start: message = "Couldn’t confirm the timer. Check Clock Minutes in Shortcuts."
                case .pause: message = "Pause unconfirmed. Check the Timers tab in Clock."
                case .resume: message = "Resume unconfirmed. Check the Timers tab in Clock."
                case .reset: message = "Reset unconfirmed. Check the Timers tab in Clock."
                }
            }
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openClockApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Clock.app"))
    }
}
