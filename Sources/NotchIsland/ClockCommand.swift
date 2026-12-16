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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus == 0, String(decoding: output, as: UTF8.self))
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

        var clockApp = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == clockBundleID }
        let existingElement = clockApp.map { AXUIElementCreateApplication($0.processIdentifier) }
        let hadWindow = existingElement.map { !windows(of: $0).isEmpty } ?? false

        if !hadWindow {
            let hiddenConfig = NSWorkspace.OpenConfiguration()
            hiddenConfig.activates = false
            hiddenConfig.hides = true
            clockApp = try? await NSWorkspace.shared.openApplication(at: clockURL, configuration: hiddenConfig)
            if let app = clockApp {
                let appAX = AXUIElementCreateApplication(app.processIdentifier)
                AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanTrue)
                for _ in 0..<40 where windows(of: appAX).isEmpty {
                    try? await Task.sleep(for: .milliseconds(40))
                }
                if windows(of: appAX).isEmpty, let timerURL = URL(string: "clock-timer://") {
                    _ = try? await NSWorkspace.shared.open(timerURL, configuration: hiddenConfig)
                    AXUIElementSetAttributeValue(appAX, kAXHiddenAttribute as CFString, kCFBooleanTrue)
                    for _ in 0..<40 where windows(of: appAX).isEmpty {
                        try? await Task.sleep(for: .milliseconds(40))
                    }
                }
            }
        }

        guard let clockApp else { return .failed }
        let appElement = AXUIElementCreateApplication(clockApp.processIdentifier)
        if !hadWindow {
            AXUIElementSetAttributeValue(appElement, kAXHiddenAttribute as CFString, kCFBooleanTrue)
        }

        guard let window = windows(of: appElement).first else {
            restoreFocusIfNeeded(previousApp: previousApp, clockBundleID: clockBundleID)
            return .failed
        }

        defer {
            if !hadWindow {
                closeWindow(window)
            }
            restoreFocusIfNeeded(previousApp: previousApp, clockBundleID: clockBundleID)
        }

        // Clock can expose disabled placeholders until its timer list finishes loading.
        var selectedTab = false
        var buttons: (AXUIElement, AXUIElement)?
        for attempt in 0..<30 {
            // Some versions of Clock don't populate their controls while hidden.
            // Reveal only a window we opened, and only before any button press.
            if attempt == 12 && !hadWindow {
                clockApp.unhide()
                selectedTab = false
            }
            if let cancel = findButton(in: window, identifier: "CancelButton"),
               let toggle = findButton(in: window, identifier: "PauseResumeButton"),
               isEnabled(cancel), (command == .reset || isEnabled(toggle)) {
                buttons = (cancel, toggle)
                break
            }
            if !selectedTab, let tab = findRadioButton(in: window, description: "Timers")
                ?? findRadioButton(in: window, description: "Timer") {
                selectedTab = AXUIElementPerformAction(tab, kAXPressAction as CFString) == .success
            }
            try? await Task.sleep(for: .milliseconds(70))
        }
        guard let (cancelButton, pauseResumeButton) = buttons else { return .failed }

        let label = [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
            .compactMap { stringAttribute(pauseResumeButton, $0 as CFString) }
            .joined(separator: " ").lowercased().split(whereSeparator: { !$0.isLetter })
        let targetButton: AXUIElement
        switch command {
        case .pause:
            if label.contains("resume") && !label.contains("pause") {
                return .sent
            }
            targetButton = pauseResumeButton
        case .resume:
            if label.contains("pause") && !label.contains("resume") {
                return .sent
            }
            targetButton = pauseResumeButton
        case .reset:
            targetButton = cancelButton
        case .start:
            return .failed
        }

        guard AXUIElementPerformAction(targetButton, kAXPressAction as CFString) == .success else {
            return .failed
        }
        try? await Task.sleep(for: .milliseconds(350))
        return .sent
    }

    private static func restoreFocusIfNeeded(previousApp: NSRunningApplication?, clockBundleID: String) {
        if let previousApp,
           previousApp.bundleIdentifier != clockBundleID,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == clockBundleID {
            previousApp.activate()
        }
    }

    private static func windows(of app: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private static func closeWindow(_ window: AXUIElement) {
        var closeButton: AnyObject?
        if AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &closeButton) == .success,
           let button = closeButton,
           CFGetTypeID(button) == AXUIElementGetTypeID() {
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        }
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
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
