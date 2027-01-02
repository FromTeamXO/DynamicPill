import Foundation
import Carbon.HIToolbox

public enum PresentationMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case notch
    case menuBar

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .notch: return "Notch & Floating Capsule"
        case .menuBar: return "Menu Bar"
        }
    }

    public var shortTitle: String {
        switch self {
        case .notch: return "Notch"
        case .menuBar: return "Menu Bar"
        }
    }
}

public enum CompactLayoutMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case multipleIndicators
    case singleMain

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .multipleIndicators: return "Several Indicators"
        case .singleMain: return "Single Main Activity"
        }
    }
}

public enum ActivityOrderMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case fixed
    case automaticPriority

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fixed: return "Fixed Order"
        case .automaticPriority: return "Automatic Priority"
        }
    }
}

public enum DisplaySelectionMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case primary
    case specific
    case allDisplays

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .primary: return "Primary Display"
        case .specific: return "Selected Display"
        case .allDisplays: return "All Displays"
        }
    }
}

public enum WorkspaceModuleID: String, CaseIterable, Codable, Sendable, Identifiable {
    case music
    case lyrics
    case fileTray
    case power
    case clock
    case systemHUD

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .music: return "Music"
        case .lyrics: return "Lyrics"
        case .fileTray: return "File Shelf"
        case .power: return "Battery & Power"
        case .clock: return "Clock & Timer"
        case .systemHUD: return "System HUD"
        }
    }

    public var symbol: String {
        switch self {
        case .music: return "music.note"
        case .lyrics: return "quote.bubble"
        case .fileTray: return "tray.and.arrow.down"
        case .power: return "battery.100"
        case .clock: return "timer"
        case .systemHUD: return "speaker.wave.2.fill"
        }
    }

    /// Modules that expose a dedicated tab in the expanded workspace panel.
    public var hasExpandedTab: Bool {
        switch self {
        case .music, .fileTray, .clock: return true
        case .lyrics, .power, .systemHUD: return false
        }
    }
}

public struct ModuleConfig: Codable, Equatable, Sendable {
    public var id: WorkspaceModuleID
    public var isEnabled: Bool
    public var alwaysShow: Bool
    public var briefAlertsEnabled: Bool

    public init(id: WorkspaceModuleID, isEnabled: Bool = true, alwaysShow: Bool = false, briefAlertsEnabled: Bool = true) {
        self.id = id
        self.isEnabled = isEnabled
        self.alwaysShow = alwaysShow
        self.briefAlertsEnabled = briefAlertsEnabled
    }
}

public enum AltHUDStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case notchCapsule
    case edgeBar
    case circularGauge

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .notchCapsule: return "Notch Capsule"
        case .edgeBar: return "Edge Bar"
        case .circularGauge: return "Circular Gauge"
        }
    }
}

public enum NotchSizePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case compact
    case balanced
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .compact: return "Compact"
        case .balanced: return "Balanced"
        case .custom: return "Custom"
        }
    }
}

public enum LiquidGlowStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case aqua
    case iceWhite
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .aqua: return "Aqua"
        case .iceWhite: return "Ice White"
        case .off: return "Off"
        }
    }
}

public struct ShortcutSpec: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32
    public var keyDisplay: String

    public static let defaultCommandPalette = ShortcutSpec(
        keyCode: UInt32(kVK_ANSI_K),
        carbonModifiers: UInt32(controlKey | optionKey),
        keyDisplay: "K"
    )

    public init(keyCode: UInt32, carbonModifiers: UInt32, keyDisplay: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.keyDisplay = keyDisplay
    }

    public var displayString: String {
        var parts = ""
        if (carbonModifiers & UInt32(controlKey)) != 0 { parts += "⌃" }
        if (carbonModifiers & UInt32(optionKey)) != 0 { parts += "⌥" }
        if (carbonModifiers & UInt32(shiftKey)) != 0 { parts += "⇧" }
        if (carbonModifiers & UInt32(cmdKey)) != 0 { parts += "⌘" }
        return parts + keyDisplay.uppercased()
    }
}
