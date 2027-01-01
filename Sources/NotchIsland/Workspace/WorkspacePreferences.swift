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
