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

public enum NotchViewStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case extended
    case compact

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .extended: return "Extended View"
        case .compact: return "Compact Bar"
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

@MainActor
public final class WorkspacePreferences: ObservableObject {
    public static let defaultFixedOrder: [WorkspaceModuleID] = [
        .music, .clock, .fileTray, .power, .lyrics, .systemHUD
    ]
    public static let defaultPriorityOrder: [WorkspaceModuleID] = [
        .systemHUD, .power, .clock, .music, .fileTray, .lyrics
    ]

    public static let defaultPanelWidth: Double = 342
    public static let defaultPanelHeight: Double = 228
    public static let panelWidthRange: ClosedRange<Double> = 308...680
    public static let panelHeightRange: ClosedRange<Double> = 180...720
    public static let fullChargeThresholdRange: ClosedRange<Int> = 80...100
    public static let lowPeripheralBatteryThresholdRange: ClosedRange<Int> = 5...50
    public static let wingPaddingRange: ClosedRange<Double> = 0.0...80.0
    public static let maxWidthRange: ClosedRange<Double> = 180.0...420.0
    public static let capsuleHeightRange: ClosedRange<Double> = 28.0...46.0
    public static let cornerRadiusRange: ClosedRange<Double> = 8.0...22.0
    public static let floatingTopInsetRange: ClosedRange<Double> = 0.0...20.0
    public static let defaultNotchWingPadding: Double = 0.0
    public static let defaultNotchMaxWidth: Double = 320.0
    public static let defaultCapsuleHeight: Double = 34.0
    public static let defaultCapsuleCornerRadius: Double = 14.0
    public static let defaultFloatingTopInset: Double = 6.0

    private enum Keys {
        static let presentationMode = "workspace.presentationMode"
        static let compactLayout = "workspace.compactLayout"
        static let orderMode = "workspace.orderMode"
        static let displaySelection = "workspace.displaySelection"
        static let preferredDisplayID = "workspace.preferredDisplayID"
        static let hideInFullscreen = "workspace.hideInFullscreen"
        static let fixedOrder = "workspace.fixedOrder"
        static let automaticPriorityOrder = "workspace.automaticPriorityOrder"
        static let moduleConfigs = "workspace.moduleConfigs"
        static let commandPaletteShortcut = "workspace.commandPaletteShortcut"
        static let knockModifier = "workspace.knockModifier"
        static let panelWidth = "workspace.panelWidth"
        static let panelHeight = "workspace.panelHeight"
        static let hideNotchEnabled = "workspace.hideNotchEnabled"
        static let altHUDStyle = "workspace.altHUDStyle"
        static let capsLockHUDEnabled = "workspace.capsLockHUDEnabled"
        static let fullChargeThreshold = "workspace.fullChargeThreshold"
        static let lowBatterySoundEnabled = "workspace.lowBatterySoundEnabled"
        static let lowPeripheralBatteryThreshold = "workspace.lowPeripheralBatteryThreshold"
        static let detachedTabs = "workspace.detachedTabs"
        static let deviceProfilePreset = "workspace.deviceProfilePreset"
        static let notchSizePreset = "workspace.notchSizePreset"
        static let perDisplayOverrides = "workspace.perDisplayOverrides"
        static let notchWingPadding = "workspace.notchWingPadding"
        static let notchMaxWidth = "workspace.notchMaxWidth"
        static let capsuleHeight = "workspace.capsuleHeight"
        static let capsuleCornerRadius = "workspace.capsuleCornerRadius"
        static let floatingTopInset = "workspace.floatingTopInset"
        static let liquidRevealEnabled = "workspace.liquidRevealEnabled"
        static let liquidGlowStyle = "workspace.liquidGlowStyle"
        static let showInDock = "workspace.showInDock"
        static let underNotchWaveformEnabled = "workspace.underNotchWaveformEnabled"
        static let notchViewStyle = "workspace.notchViewStyle"
        static let legacyAlwaysShowBattery = "alwaysShowBattery"
        static let legacyLyricsEnabled = "lyricsEnabled"
    }

    private let defaults: UserDefaults?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    @Published public private(set) var presentationMode: PresentationMode
    @Published public private(set) var compactLayout: CompactLayoutMode
    @Published public private(set) var orderMode: ActivityOrderMode
    @Published public private(set) var displaySelection: DisplaySelectionMode
    @Published public private(set) var preferredDisplayID: UInt32?
    @Published public private(set) var hideInFullscreen: Bool
    @Published public private(set) var fixedOrder: [WorkspaceModuleID]
    @Published public private(set) var automaticPriorityOrder: [WorkspaceModuleID]
    @Published public private(set) var moduleConfigs: [WorkspaceModuleID: ModuleConfig]
    @Published public private(set) var commandPaletteShortcut: ShortcutSpec
    @Published public private(set) var knockModifier: KnockModifier
    @Published public private(set) var panelWidth: Double
    @Published public private(set) var panelHeight: Double
    @Published public private(set) var hideNotchEnabled: Bool
    @Published public private(set) var altHUDStyle: AltHUDStyle
    @Published public private(set) var capsLockHUDEnabled: Bool
    @Published public private(set) var fullChargeThreshold: Int
    @Published public private(set) var lowBatterySoundEnabled: Bool
    @Published public private(set) var lowPeripheralBatteryThreshold: Int
    @Published public private(set) var detachedTabs: [WorkspaceModuleID]
    @Published public private(set) var deviceProfilePreset: DeviceProfilePreset
    @Published public private(set) var notchSizePreset: NotchSizePreset
    @Published public private(set) var perDisplayOverrides: [String: CustomDisplayMetrics]
    @Published public private(set) var notchWingPadding: Double
    @Published public private(set) var notchMaxWidth: Double
    @Published public private(set) var capsuleHeight: Double
    @Published public private(set) var capsuleCornerRadius: Double
    @Published public private(set) var floatingTopInset: Double
    @Published public private(set) var liquidRevealEnabled: Bool
    @Published public private(set) var liquidGlowStyle: LiquidGlowStyle
    @Published public private(set) var showInDock: Bool
    @Published public private(set) var underNotchWaveformEnabled: Bool
    @Published public private(set) var notchViewStyle: NotchViewStyle

    public init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults

        if let raw = defaults?.string(forKey: Keys.presentationMode),
           let mode = PresentationMode(rawValue: raw) {
            self.presentationMode = mode
        } else {
            self.presentationMode = .notch
        }

        if let raw = defaults?.string(forKey: Keys.compactLayout),
           let mode = CompactLayoutMode(rawValue: raw) {
            self.compactLayout = mode
        } else {
            self.compactLayout = .multipleIndicators
        }

        if let raw = defaults?.string(forKey: Keys.orderMode),
           let mode = ActivityOrderMode(rawValue: raw) {
            self.orderMode = mode
        } else {
            self.orderMode = .fixed
        }

        if let raw = defaults?.string(forKey: Keys.displaySelection),
           let mode = DisplaySelectionMode(rawValue: raw) {
            self.displaySelection = mode
        } else {
            self.displaySelection = .primary
        }

        if let defaults, defaults.object(forKey: Keys.preferredDisplayID) != nil {
            self.preferredDisplayID = UInt32(max(0, defaults.integer(forKey: Keys.preferredDisplayID)))
        } else {
            self.preferredDisplayID = nil
        }

        if let defaults, defaults.object(forKey: Keys.hideInFullscreen) != nil {
            self.hideInFullscreen = defaults.bool(forKey: Keys.hideInFullscreen)
        } else {
            self.hideInFullscreen = true
        }

        self.fixedOrder = Self.loadOrder(key: Keys.fixedOrder, defaults: defaults, fallback: Self.defaultFixedOrder, decoder: decoder)
        self.automaticPriorityOrder = Self.loadOrder(key: Keys.automaticPriorityOrder, defaults: defaults, fallback: Self.defaultPriorityOrder, decoder: decoder)

        var configs: [WorkspaceModuleID: ModuleConfig] = [:]
        for id in WorkspaceModuleID.allCases {
            configs[id] = ModuleConfig(id: id)
        }
        if let data = defaults?.data(forKey: Keys.moduleConfigs),
           let decoded = try? decoder.decode([ModuleConfig].self, from: data) {
            for item in decoded {
                configs[item.id] = item
            }
        } else if let defaults {
            // Migrate legacy flags when workspace config is initialized for the first time.
            if defaults.object(forKey: Keys.legacyAlwaysShowBattery) != nil {
                configs[.power]?.alwaysShow = defaults.bool(forKey: Keys.legacyAlwaysShowBattery)
            }
            if defaults.object(forKey: Keys.legacyLyricsEnabled) != nil {
                configs[.lyrics]?.isEnabled = defaults.bool(forKey: Keys.legacyLyricsEnabled)
            }
        }
        self.moduleConfigs = configs

        if let data = defaults?.data(forKey: Keys.commandPaletteShortcut),
           let shortcut = try? decoder.decode(ShortcutSpec.self, from: data) {
            self.commandPaletteShortcut = shortcut
        } else {
            self.commandPaletteShortcut = .defaultCommandPalette
        }

        if let raw = defaults?.string(forKey: Keys.knockModifier),
           let modifier = KnockModifier(rawValue: raw) {
            self.knockModifier = modifier
        } else {
            self.knockModifier = .option
        }

        if let defaults, defaults.object(forKey: Keys.panelWidth) != nil {
            self.panelWidth = Self.clamp(defaults.double(forKey: Keys.panelWidth), to: Self.panelWidthRange)
        } else {
            self.panelWidth = Self.defaultPanelWidth
        }

        if let defaults, defaults.object(forKey: Keys.panelHeight) != nil {
            self.panelHeight = Self.clamp(defaults.double(forKey: Keys.panelHeight), to: Self.panelHeightRange)
        } else {
            self.panelHeight = Self.defaultPanelHeight
        }

        self.hideNotchEnabled = defaults?.bool(forKey: Keys.hideNotchEnabled) ?? false

        if let raw = defaults?.string(forKey: Keys.altHUDStyle),
           let style = AltHUDStyle(rawValue: raw) {
            self.altHUDStyle = style
        } else {
            self.altHUDStyle = .notchCapsule
        }

        if let defaults, defaults.object(forKey: Keys.capsLockHUDEnabled) != nil {
            self.capsLockHUDEnabled = defaults.bool(forKey: Keys.capsLockHUDEnabled)
        } else {
            self.capsLockHUDEnabled = true
        }

        if let defaults, defaults.object(forKey: Keys.fullChargeThreshold) != nil {
            self.fullChargeThreshold = Self.clamp(defaults.integer(forKey: Keys.fullChargeThreshold), to: Self.fullChargeThresholdRange)
        } else {
            self.fullChargeThreshold = 100
        }

        self.lowBatterySoundEnabled = defaults?.bool(forKey: Keys.lowBatterySoundEnabled) ?? false

        if let defaults, defaults.object(forKey: Keys.lowPeripheralBatteryThreshold) != nil {
            self.lowPeripheralBatteryThreshold = Self.clamp(defaults.integer(forKey: Keys.lowPeripheralBatteryThreshold), to: Self.lowPeripheralBatteryThresholdRange)
        } else {
            self.lowPeripheralBatteryThreshold = 20
        }

        if let data = defaults?.data(forKey: Keys.detachedTabs),
           let raw = try? decoder.decode([WorkspaceModuleID].self, from: data) {
            self.detachedTabs = Self.sanitizeDetachedTabs(raw)
        } else {
            self.detachedTabs = []
        }

        if let raw = defaults?.string(forKey: Keys.deviceProfilePreset),
           let preset = DeviceProfilePreset(rawValue: raw) {
            self.deviceProfilePreset = preset
        } else {
            self.deviceProfilePreset = .autoDetect
        }

        if let raw = defaults?.string(forKey: Keys.notchSizePreset),
           let preset = NotchSizePreset(rawValue: raw) {
            self.notchSizePreset = preset
        } else {
            self.notchSizePreset = .compact
        }

        if let data = defaults?.data(forKey: Keys.perDisplayOverrides),
           let decoded = try? decoder.decode([String: CustomDisplayMetrics].self, from: data) {
            self.perDisplayOverrides = decoded
        } else {
            self.perDisplayOverrides = [:]
        }

        if let defaults, defaults.object(forKey: Keys.notchWingPadding) != nil {
            self.notchWingPadding = Self.clamp(defaults.double(forKey: Keys.notchWingPadding), to: Self.wingPaddingRange)
        } else {
            self.notchWingPadding = Self.defaultNotchWingPadding
        }

        if let defaults, defaults.object(forKey: Keys.notchMaxWidth) != nil {
            self.notchMaxWidth = Self.clamp(defaults.double(forKey: Keys.notchMaxWidth), to: Self.maxWidthRange)
        } else {
            self.notchMaxWidth = Self.defaultNotchMaxWidth
        }

        if let defaults, defaults.object(forKey: Keys.capsuleHeight) != nil {
            self.capsuleHeight = Self.clamp(defaults.double(forKey: Keys.capsuleHeight), to: Self.capsuleHeightRange)
        } else {
            self.capsuleHeight = Self.defaultCapsuleHeight
        }

        if let defaults, defaults.object(forKey: Keys.capsuleCornerRadius) != nil {
            self.capsuleCornerRadius = Self.clamp(defaults.double(forKey: Keys.capsuleCornerRadius), to: Self.cornerRadiusRange)
        } else {
            self.capsuleCornerRadius = Self.defaultCapsuleCornerRadius
        }

        if let defaults, defaults.object(forKey: Keys.floatingTopInset) != nil {
            self.floatingTopInset = Self.clamp(defaults.double(forKey: Keys.floatingTopInset), to: Self.floatingTopInsetRange)
        } else {
            self.floatingTopInset = Self.defaultFloatingTopInset
        }

        if let defaults, defaults.object(forKey: Keys.liquidRevealEnabled) != nil {
            self.liquidRevealEnabled = defaults.bool(forKey: Keys.liquidRevealEnabled)
        } else {
            self.liquidRevealEnabled = true
        }

        if let raw = defaults?.string(forKey: Keys.liquidGlowStyle),
           let style = LiquidGlowStyle(rawValue: raw) {
            self.liquidGlowStyle = style
        } else {
            self.liquidGlowStyle = .aqua
        }

        if let defaults, defaults.object(forKey: Keys.showInDock) != nil {
            self.showInDock = defaults.bool(forKey: Keys.showInDock)
        } else {
            self.showInDock = false
        }

        if let defaults, defaults.object(forKey: Keys.underNotchWaveformEnabled) != nil {
            self.underNotchWaveformEnabled = defaults.bool(forKey: Keys.underNotchWaveformEnabled)
        } else {
            self.underNotchWaveformEnabled = true
        }

        if let raw = defaults?.string(forKey: Keys.notchViewStyle),
           let style = NotchViewStyle(rawValue: raw) {
            self.notchViewStyle = style
        } else {
            self.notchViewStyle = .extended
        }
    }

    private static func clamp<T: Comparable>(_ value: T, to range: ClosedRange<T>) -> T {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func sanitizeDetachedTabs(_ tabs: [WorkspaceModuleID]) -> [WorkspaceModuleID] {
        var seen = Set<WorkspaceModuleID>()
        return tabs.filter { $0.hasExpandedTab && seen.insert($0).inserted }
    }

    private static func loadOrder(
        key: String,
        defaults: UserDefaults?,
        fallback: [WorkspaceModuleID],
        decoder: JSONDecoder
    ) -> [WorkspaceModuleID] {
        guard let data = defaults?.data(forKey: key),
              let raw = try? decoder.decode([WorkspaceModuleID].self, from: data) else {
            return fallback
        }
        var seen = Set<WorkspaceModuleID>()
        var result = raw.filter { seen.insert($0).inserted }
        for id in fallback where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    public func config(for id: WorkspaceModuleID) -> ModuleConfig {
        moduleConfigs[id] ?? ModuleConfig(id: id)
    }

    public func isEnabled(_ id: WorkspaceModuleID) -> Bool {
        config(for: id).isEnabled
    }

    public func alwaysShow(_ id: WorkspaceModuleID) -> Bool {
        config(for: id).alwaysShow
    }

    public func briefAlertsEnabled(_ id: WorkspaceModuleID) -> Bool {
        config(for: id).briefAlertsEnabled
    }

    public func setPresentationMode(_ mode: PresentationMode) {
        guard presentationMode != mode else { return }
        presentationMode = mode
        defaults?.set(mode.rawValue, forKey: Keys.presentationMode)
    }

    public func setCompactLayout(_ mode: CompactLayoutMode) {
        guard compactLayout != mode else { return }
        compactLayout = mode
        defaults?.set(mode.rawValue, forKey: Keys.compactLayout)
    }

    public func setOrderMode(_ mode: ActivityOrderMode) {
        guard orderMode != mode else { return }
        orderMode = mode
        defaults?.set(mode.rawValue, forKey: Keys.orderMode)
    }

    public func setDisplaySelection(_ mode: DisplaySelectionMode) {
        guard displaySelection != mode else { return }
        displaySelection = mode
        defaults?.set(mode.rawValue, forKey: Keys.displaySelection)
    }

    public func setPreferredDisplayID(_ id: UInt32?) {
        preferredDisplayID = id
        if let id {
            defaults?.set(Int(id), forKey: Keys.preferredDisplayID)
        } else {
            defaults?.removeObject(forKey: Keys.preferredDisplayID)
        }
    }

    public func setHideInFullscreen(_ hide: Bool) {
        guard hideInFullscreen != hide else { return }
        hideInFullscreen = hide
        defaults?.set(hide, forKey: Keys.hideInFullscreen)
    }

    public func setEnabled(_ enabled: Bool, for id: WorkspaceModuleID) {
        var cfg = config(for: id)
        guard cfg.isEnabled != enabled else { return }
        cfg.isEnabled = enabled
        moduleConfigs[id] = cfg
        persistConfigs()
    }

    public func setAlwaysShow(_ always: Bool, for id: WorkspaceModuleID) {
        var cfg = config(for: id)
        guard cfg.alwaysShow != always else { return }
        cfg.alwaysShow = always
        moduleConfigs[id] = cfg
        persistConfigs()
    }

    public func setBriefAlertsEnabled(_ enabled: Bool, for id: WorkspaceModuleID) {
        var cfg = config(for: id)
        guard cfg.briefAlertsEnabled != enabled else { return }
        cfg.briefAlertsEnabled = enabled
        moduleConfigs[id] = cfg
        persistConfigs()
    }

    public func setFixedOrder(_ order: [WorkspaceModuleID]) {
        let normalized = normalize(order, fallback: Self.defaultFixedOrder)
        fixedOrder = normalized
        if let data = try? encoder.encode(normalized) {
            defaults?.set(data, forKey: Keys.fixedOrder)
        }
    }

    public func setAutomaticPriorityOrder(_ order: [WorkspaceModuleID]) {
        let normalized = normalize(order, fallback: Self.defaultPriorityOrder)
        automaticPriorityOrder = normalized
        if let data = try? encoder.encode(normalized) {
            defaults?.set(data, forKey: Keys.automaticPriorityOrder)
        }
    }

    public func moveModule(_ id: WorkspaceModuleID, offset: Int, inPriorityOrder: Bool = false) {
        var list = inPriorityOrder ? automaticPriorityOrder : fixedOrder
        guard let index = list.firstIndex(of: id) else { return }
        let target = min(max(index + offset, 0), list.count - 1)
        guard target != index else { return }
        list.remove(at: index)
        list.insert(id, at: target)
        if inPriorityOrder {
            setAutomaticPriorityOrder(list)
        } else {
            setFixedOrder(list)
        }
    }

    public func setCommandPaletteShortcut(_ shortcut: ShortcutSpec) {
        guard commandPaletteShortcut != shortcut else { return }
        commandPaletteShortcut = shortcut
        if let data = try? encoder.encode(shortcut) {
            defaults?.set(data, forKey: Keys.commandPaletteShortcut)
        }
    }

    public func setKnockModifier(_ modifier: KnockModifier) {
        guard knockModifier != modifier else { return }
        knockModifier = modifier
        defaults?.set(modifier.rawValue, forKey: Keys.knockModifier)
    }

    public func setPanelWidth(_ width: Double) {
        let clamped = Self.clamp(width, to: Self.panelWidthRange)
        guard panelWidth != clamped else { return }
        panelWidth = clamped
        defaults?.set(clamped, forKey: Keys.panelWidth)
    }

    public func setPanelHeight(_ height: Double) {
        let clamped = Self.clamp(height, to: Self.panelHeightRange)
        guard panelHeight != clamped else { return }
        panelHeight = clamped
        defaults?.set(clamped, forKey: Keys.panelHeight)
    }

    public func resetPanelSize() {
        setPanelWidth(Self.defaultPanelWidth)
        setPanelHeight(Self.defaultPanelHeight)
    }

    public func setHideNotchEnabled(_ enabled: Bool) {
        guard hideNotchEnabled != enabled else { return }
        hideNotchEnabled = enabled
        defaults?.set(enabled, forKey: Keys.hideNotchEnabled)
    }

    public func setAltHUDStyle(_ style: AltHUDStyle) {
        guard altHUDStyle != style else { return }
        altHUDStyle = style
        defaults?.set(style.rawValue, forKey: Keys.altHUDStyle)
    }

    public func setCapsLockHUDEnabled(_ enabled: Bool) {
        guard capsLockHUDEnabled != enabled else { return }
        capsLockHUDEnabled = enabled
        defaults?.set(enabled, forKey: Keys.capsLockHUDEnabled)
    }

    public func setFullChargeThreshold(_ threshold: Int) {
        let clamped = Self.clamp(threshold, to: Self.fullChargeThresholdRange)
        guard fullChargeThreshold != clamped else { return }
        fullChargeThreshold = clamped
        defaults?.set(clamped, forKey: Keys.fullChargeThreshold)
    }

    public func setLowBatterySoundEnabled(_ enabled: Bool) {
        guard lowBatterySoundEnabled != enabled else { return }
        lowBatterySoundEnabled = enabled
        defaults?.set(enabled, forKey: Keys.lowBatterySoundEnabled)
    }

    public func setLowPeripheralBatteryThreshold(_ threshold: Int) {
        let clamped = Self.clamp(threshold, to: Self.lowPeripheralBatteryThresholdRange)
        guard lowPeripheralBatteryThreshold != clamped else { return }
        lowPeripheralBatteryThreshold = clamped
        defaults?.set(clamped, forKey: Keys.lowPeripheralBatteryThreshold)
    }

    public func isDetached(_ id: WorkspaceModuleID) -> Bool {
        detachedTabs.contains(id)
    }

    public func setDetached(_ detached: Bool, for id: WorkspaceModuleID) {
        guard id.hasExpandedTab else { return }
        var updated = detachedTabs
        if detached {
            if !updated.contains(id) {
                updated.append(id)
            }
        } else {
            updated.removeAll { $0 == id }
        }
        guard updated != detachedTabs else { return }
        detachedTabs = Self.sanitizeDetachedTabs(updated)
        if let data = try? encoder.encode(detachedTabs) {
            defaults?.set(data, forKey: Keys.detachedTabs)
        }
    }

    public func toggleDetached(_ id: WorkspaceModuleID) {
        setDetached(!isDetached(id), for: id)
    }

    public func setDeviceProfilePreset(_ preset: DeviceProfilePreset) {
        guard deviceProfilePreset != preset else { return }
        deviceProfilePreset = preset
        defaults?.set(preset.rawValue, forKey: Keys.deviceProfilePreset)
    }

    public func applyNotchSizePreset(_ preset: NotchSizePreset) {
        notchSizePreset = preset
        defaults?.set(preset.rawValue, forKey: Keys.notchSizePreset)
        switch preset {
        case .compact:
            notchWingPadding = 0
            notchMaxWidth = 260
            defaults?.set(0.0, forKey: Keys.notchWingPadding)
            defaults?.set(260.0, forKey: Keys.notchMaxWidth)
        case .balanced:
            notchWingPadding = 24
            notchMaxWidth = 320
            defaults?.set(24.0, forKey: Keys.notchWingPadding)
            defaults?.set(320.0, forKey: Keys.notchMaxWidth)
        case .custom:
            break
        }
    }

    public func override(for displayID: UInt32) -> CustomDisplayMetrics? {
        perDisplayOverrides[String(displayID)]
    }

    public func setDisplayOverride(_ override: CustomDisplayMetrics?, for displayID: UInt32) {
        let key = String(displayID)
        if let override {
            perDisplayOverrides[key] = override
        } else {
            perDisplayOverrides.removeValue(forKey: key)
        }
        if let data = try? encoder.encode(perDisplayOverrides) {
            defaults?.set(data, forKey: Keys.perDisplayOverrides)
        }
    }

    public func setNotchWingPadding(_ padding: Double) {
        let clamped = Self.clamp(padding, to: Self.wingPaddingRange)
        notchWingPadding = clamped
        defaults?.set(clamped, forKey: Keys.notchWingPadding)
        if notchSizePreset != .custom {
            notchSizePreset = .custom
            defaults?.set(NotchSizePreset.custom.rawValue, forKey: Keys.notchSizePreset)
        }
    }

    public func setNotchMaxWidth(_ width: Double) {
        let clamped = Self.clamp(width, to: Self.maxWidthRange)
        guard notchMaxWidth != clamped else { return }
        notchMaxWidth = clamped
        defaults?.set(clamped, forKey: Keys.notchMaxWidth)
    }

    public func setCapsuleHeight(_ height: Double) {
        let clamped = Self.clamp(height, to: Self.capsuleHeightRange)
        guard capsuleHeight != clamped else { return }
        capsuleHeight = clamped
        defaults?.set(clamped, forKey: Keys.capsuleHeight)
    }

    public func setCapsuleCornerRadius(_ radius: Double) {
        let clamped = Self.clamp(radius, to: Self.cornerRadiusRange)
        guard capsuleCornerRadius != clamped else { return }
        capsuleCornerRadius = clamped
        defaults?.set(clamped, forKey: Keys.capsuleCornerRadius)
    }

    public func setFloatingTopInset(_ inset: Double) {
        let clamped = Self.clamp(inset, to: Self.floatingTopInsetRange)
        guard floatingTopInset != clamped else { return }
        floatingTopInset = clamped
        defaults?.set(clamped, forKey: Keys.floatingTopInset)
    }

    public func setLiquidRevealEnabled(_ enabled: Bool) {
        guard liquidRevealEnabled != enabled else { return }
        liquidRevealEnabled = enabled
        defaults?.set(enabled, forKey: Keys.liquidRevealEnabled)
    }

    public func setLiquidGlowStyle(_ style: LiquidGlowStyle) {
        guard liquidGlowStyle != style else { return }
        liquidGlowStyle = style
        defaults?.set(style.rawValue, forKey: Keys.liquidGlowStyle)
    }

    public func setShowInDock(_ enabled: Bool) {
        guard showInDock != enabled else { return }
        showInDock = enabled
        defaults?.set(enabled, forKey: Keys.showInDock)
    }

    public func setUnderNotchWaveformEnabled(_ enabled: Bool) {
        guard underNotchWaveformEnabled != enabled else { return }
        underNotchWaveformEnabled = enabled
        defaults?.set(enabled, forKey: Keys.underNotchWaveformEnabled)
    }

    public func setNotchViewStyle(_ style: NotchViewStyle) {
        guard notchViewStyle != style else { return }
        notchViewStyle = style
        defaults?.set(style.rawValue, forKey: Keys.notchViewStyle)
    }

    public func resetNotchGeometry(for displayID: UInt32? = nil) {
        if let displayID {
            setDisplayOverride(nil, for: displayID)
            return
        }
        perDisplayOverrides.removeAll()
        defaults?.removeObject(forKey: Keys.perDisplayOverrides)
        deviceProfilePreset = .autoDetect
        defaults?.set(DeviceProfilePreset.autoDetect.rawValue, forKey: Keys.deviceProfilePreset)
        notchSizePreset = .compact
        defaults?.set(NotchSizePreset.compact.rawValue, forKey: Keys.notchSizePreset)
        notchWingPadding = Self.defaultNotchWingPadding
        notchMaxWidth = Self.defaultNotchMaxWidth
        capsuleHeight = Self.defaultCapsuleHeight
        capsuleCornerRadius = Self.defaultCapsuleCornerRadius
        floatingTopInset = Self.defaultFloatingTopInset
        defaults?.set(notchWingPadding, forKey: Keys.notchWingPadding)
        defaults?.set(notchMaxWidth, forKey: Keys.notchMaxWidth)
        defaults?.set(capsuleHeight, forKey: Keys.capsuleHeight)
        defaults?.set(capsuleCornerRadius, forKey: Keys.capsuleCornerRadius)
        defaults?.set(floatingTopInset, forKey: Keys.floatingTopInset)
    }

    /// Computes ordered compact indicators respecting enablement, Always Show,
    /// fixed vs automatic priority ordering (with fixed order tie-breaking), and
    /// compact layout mode (several indicators vs single main activity).
    public func visibleCompactModules(
        active: Set<WorkspaceModuleID>,
        maxCount: Int? = nil
    ) -> [WorkspaceModuleID] {
        let fixedRank = Dictionary(uniqueKeysWithValues: fixedOrder.enumerated().map { ($1, $0) })
        let candidates = fixedOrder.filter { id in
            guard isEnabled(id) else { return false }
            return active.contains(id) || alwaysShow(id)
        }

        let ordered: [WorkspaceModuleID]
        switch orderMode {
        case .fixed:
            ordered = candidates
        case .automaticPriority:
            let priorityRank = Dictionary(uniqueKeysWithValues: automaticPriorityOrder.enumerated().map { ($1, $0) })
            ordered = candidates.sorted { lhs, rhs in
                let lhsActive = active.contains(lhs)
                let rhsActive = active.contains(rhs)
                if lhsActive != rhsActive { return lhsActive }
                let lp = priorityRank[lhs] ?? Int.max
                let rp = priorityRank[rhs] ?? Int.max
                if lp != rp { return lp < rp }
                return (fixedRank[lhs] ?? Int.max) < (fixedRank[rhs] ?? Int.max)
            }
        }

        if compactLayout == .singleMain {
            return Array(ordered.prefix(1))
        }
        if let maxCount, maxCount >= 0 {
            return Array(ordered.prefix(maxCount))
        }
        return ordered
    }

    /// Enabled modules that expose tabs, ordered according to the user's fixed order.
    public func orderedEnabledTabModules() -> [WorkspaceModuleID] {
        fixedOrder.filter { $0.hasExpandedTab && isEnabled($0) }
    }

    /// Determines whether a transient alert for the given module may be displayed now.
    public func shouldShowTransientAlert(
        for moduleID: WorkspaceModuleID,
        isFullscreenHidden: Bool,
        isDragActive: Bool,
        isCommandEntryActive: Bool
    ) -> Bool {
        guard isEnabled(moduleID), briefAlertsEnabled(moduleID) else { return false }
        if isFullscreenHidden { return false }
        if isDragActive || isCommandEntryActive { return false }
        return true
    }

    private func persistConfigs() {
        let list = WorkspaceModuleID.allCases.map { config(for: $0) }
        if let data = try? encoder.encode(list) {
            defaults?.set(data, forKey: Keys.moduleConfigs)
        }
    }

    private func normalize(_ order: [WorkspaceModuleID], fallback: [WorkspaceModuleID]) -> [WorkspaceModuleID] {
        var seen = Set<WorkspaceModuleID>()
        var result = order.filter { seen.insert($0).inserted }
        for id in fallback where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }
}
