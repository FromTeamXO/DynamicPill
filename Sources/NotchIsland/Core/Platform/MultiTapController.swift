import Foundation

/// User-assignable actions for 1..5 consecutive taps on the Notch capsule or Menu Bar Pill.
/// Included in the Free plan so every user can map Camera Mirror, Teleprompter, Mini Settings,
/// or any quick utility to effortless multi-tap gestures.
enum TapAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case toggleIsland
    case miniSettings
    case openSettings
    case cameraMirror
    case teleprompter
    case commandPalette
    case openFileTray
    case openTools
    case toggleMicMute
    case toggleKeepAwake
    case pickColor
    case captureScreen
    case toggleHideNotch
    case cleaningLock
    case togglePlayPause

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Off"
        case .toggleIsland: return "Open Island / Workspace"
        case .miniSettings: return "Mini Settings"
        case .openSettings: return "Full Settings"
        case .cameraMirror: return "Camera Mirror"
        case .teleprompter: return "Teleprompter"
        case .commandPalette: return "Command Palette"
        case .openFileTray: return "File Tray"
        case .openTools: return "Tools Tab"
        case .toggleMicMute: return "Mute / Unmute Mic"
        case .toggleKeepAwake: return "Keep Awake"
        case .pickColor: return "Color Eyedropper (#HEX)"
        case .captureScreen: return "Screenshot to Shelf"
        case .toggleHideNotch: return "Hide / Show Notch Bar"
        case .cleaningLock: return "Keyboard Cleaning Lock"
        case .togglePlayPause: return "Play / Pause Media"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "slash.circle"
        case .toggleIsland: return "rectangle.topthird.inset.filled"
        case .miniSettings: return "slider.horizontal.3"
        case .openSettings: return "gearshape.fill"
        case .cameraMirror: return "web.camera.fill"
        case .teleprompter: return "text.justify.left"
        case .commandPalette: return "command"
        case .openFileTray: return "tray.and.arrow.down.fill"
        case .openTools: return "square.grid.2x2.fill"
        case .toggleMicMute: return "mic.slash.fill"
        case .toggleKeepAwake: return "cup.and.saucer.fill"
        case .pickColor: return "eyedropper"
        case .captureScreen: return "camera.viewfinder"
        case .toggleHideNotch: return "eye.slash"
        case .cleaningLock: return "lock.shield.fill"
        case .togglePlayPause: return "playpause.fill"
        }
    }
}

/// Pure, clock-agnostic 1..5 tap recognizer.
/// Fires immediately with 0 ms latency when `tapCount == maxConfiguredTap`; otherwise waits
/// `tapWindow` to distinguish e.g. 1-tap Island vs 2-tap Mini Settings vs 3/4/5-tap custom tools.
struct MultiTapDetector: Sendable {
    static let defaultWindow: TimeInterval = 0.26
    static let supportedRange = 1...5

    private(set) var count: Int = 0
    private var lastTapUptime: TimeInterval?
    let tapWindow: TimeInterval

    init(tapWindow: TimeInterval = Self.defaultWindow) {
        self.tapWindow = max(0.08, tapWindow)
    }

    enum StepResult: Equatable, Sendable {
        case wait(count: Int, delay: TimeInterval)
        case fireNow(count: Int)
    }

    mutating func registerTap(at uptime: TimeInterval, maxConfiguredTap: Int) -> StepResult {
        let clampedMax = min(max(1, maxConfiguredTap), 5)
        if let last = lastTapUptime, (uptime - last) <= tapWindow {
            count = min(count + 1, 5)
        } else {
            count = 1
        }
        lastTapUptime = uptime

        if count >= clampedMax {
            let fired = count
            reset()
            return .fireNow(count: fired)
        }
        return .wait(count: count, delay: tapWindow)
    }

    mutating func flush() -> Int? {
        guard count > 0 else { return nil }
        let fired = count
        reset()
        return fired
    }

    mutating func reset() {
        count = 0
        lastTapUptime = nil
    }
}

/// Persisted preferences + live tap dispatcher for customizable 1..5 taps (Free plan).
/// Shared across both Notch Overlay mode and Menu Bar Pill mode.
@MainActor
final class MultiTapController: ObservableObject {
    nonisolated static let keyPrefix = "controls.multiTap."

    static let defaultBindings: [Int: TapAction] = [
        1: .toggleIsland,
        2: .miniSettings,
        3: .none,
        4: .none,
        5: .none
    ]

    @Published private(set) var bindings: [Int: TapAction]
    private let defaults: UserDefaults?
    private var detector = MultiTapDetector()
    private var pendingTask: Task<Void, Never>?

    var onDispatchAction: ((TapAction) -> Void)?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        var loaded = Self.defaultBindings
        if let defaults {
            for taps in MultiTapDetector.supportedRange {
                let key = Self.defaultsKey(for: taps)
                if let raw = defaults.string(forKey: key), let action = TapAction(rawValue: raw) {
                    loaded[taps] = action
                }
            }
        }
        self.bindings = loaded
    }

    nonisolated static func defaultsKey(for taps: Int) -> String {
        keyPrefix + "\(taps)"
    }

    func action(for taps: Int) -> TapAction {
        bindings[taps] ?? .none
    }

    func setAction(_ action: TapAction, for taps: Int) {
        guard MultiTapDetector.supportedRange.contains(taps) else { return }
        bindings[taps] = action
        defaults?.set(action.rawValue, forKey: Self.defaultsKey(for: taps))
    }

    func resetDefaults() {
        bindings = Self.defaultBindings
        for taps in MultiTapDetector.supportedRange {
            defaults?.set(Self.defaultBindings[taps]?.rawValue ?? TapAction.none.rawValue, forKey: Self.defaultsKey(for: taps))
        }
    }

    var maxConfiguredTap: Int {
        for taps in MultiTapDetector.supportedRange.reversed() {
            if action(for: taps) != .none { return taps }
        }
        return 1
    }

    func registerTap(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        pendingTask?.cancel()
        pendingTask = nil

        switch detector.registerTap(at: uptime, maxConfiguredTap: maxConfiguredTap) {
        case .fireNow(let count):
            let resolved = action(for: count)
            if resolved != .none {
                onDispatchAction?(resolved)
            }
        case .wait(_, let delay):
            pendingTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self else { return }
                self.pendingTask = nil
                guard let count = self.detector.flush() else { return }
                let resolved = self.action(for: count)
                if resolved != .none {
                    self.onDispatchAction?(resolved)
                }
            }
        }
    }

    func cancelPending() {
        pendingTask?.cancel()
        pendingTask = nil
        detector.reset()
    }
}
