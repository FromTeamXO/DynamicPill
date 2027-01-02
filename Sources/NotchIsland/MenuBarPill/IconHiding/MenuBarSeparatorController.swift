import AppKit
import Combine
import Foundation

/// Bartender-style menu-bar icon separator and toggle chevron.
/// Off by default, uses only public `NSStatusBar` / `NSStatusItem` APIs, and runs with 0% idle CPU.
/// Users can `⌘`-drag menu-bar icons to the left of the separator to hide them when collapsed.
@MainActor
final class MenuBarSeparatorController: ObservableObject {
    nonisolated static let enabledDefaultsKey = "menuBarSeparator.enabled"
    nonisolated static let hiddenDefaultsKey = "menuBarSeparator.iconsHidden"
    nonisolated static let autoRehideDefaultsKey = "menuBarSeparator.autoRehideSeconds"
    nonisolated static let autoRehidePresets: [Int] = [0, 5, 10, 15, 30]
    nonisolated static let collapsedSeparatorLength: CGFloat = 10_000
    nonisolated static let expandedSeparatorLength: CGFloat = 20

    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var iconsHidden: Bool = false
    @Published private(set) var autoRehideSeconds: Int = 0

    var isAutoRehidePending: Bool { autoRehideTask != nil }

    private let defaults: UserDefaults?
    private let installStatusItems: Bool
    nonisolated(unsafe) private var autoRehideTask: Task<Void, Never>?
    nonisolated(unsafe) private var chevronItem: NSStatusItem?
    nonisolated(unsafe) private var separatorItem: NSStatusItem?
    private var toggleTarget: MenuBarSeparatorActionTarget?

    init(defaults: UserDefaults? = .standard, installStatusItems: Bool = true) {
        self.defaults = defaults
        self.installStatusItems = installStatusItems
        self.isEnabled = defaults?.bool(forKey: Self.enabledDefaultsKey) ?? false
        self.iconsHidden = defaults?.bool(forKey: Self.hiddenDefaultsKey) ?? false
        let savedDelay = defaults?.integer(forKey: Self.autoRehideDefaultsKey) ?? 0
        self.autoRehideSeconds = Self.clampedAutoRehideSeconds(savedDelay)

        if isEnabled && installStatusItems {
            ensureStatusItemsInstalled()
            applyAppearance()
        }
        if isEnabled && !iconsHidden && autoRehideSeconds > 0 {
            scheduleAutoRehide()
        }
    }

    deinit {
        autoRehideTask?.cancel()
        autoRehideTask = nil
        let chevron = chevronItem
        let separator = separatorItem
        chevronItem = nil
        separatorItem = nil
        guard chevron != nil || separator != nil else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                if let chevron { NSStatusBar.system.removeStatusItem(chevron) }
                if let separator { NSStatusBar.system.removeStatusItem(separator) }
            }
        } else {
            nonisolated(unsafe) let c = chevron
            nonisolated(unsafe) let s = separator
            DispatchQueue.main.async {
                if let c { NSStatusBar.system.removeStatusItem(c) }
                if let s { NSStatusBar.system.removeStatusItem(s) }
            }
        }
    }

    nonisolated static func clampedAutoRehideSeconds(_ seconds: Int) -> Int {
        min(max(seconds, 0), 300)
    }

    nonisolated static func separatorLength(isHidden: Bool) -> CGFloat {
        isHidden ? collapsedSeparatorLength : expandedSeparatorLength
    }

    func setAutoRehideSeconds(_ seconds: Int) {
        let clamped = Self.clampedAutoRehideSeconds(seconds)
        autoRehideSeconds = clamped
        defaults?.set(clamped, forKey: Self.autoRehideDefaultsKey)
        if clamped == 0 {
            cancelAutoRehide()
        } else if isEnabled && !iconsHidden {
            scheduleAutoRehide()
        }
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledDefaultsKey)
        if enabled {
            if installStatusItems {
                ensureStatusItemsInstalled()
                applyAppearance()
            }
            if !iconsHidden && autoRehideSeconds > 0 {
                scheduleAutoRehide()
            }
        } else {
            cancelAutoRehide()
            removeStatusItems()
        }
    }

    func toggleHidden() {
        setHidden(!iconsHidden)
    }

    func setHidden(_ hidden: Bool) {
        iconsHidden = hidden
        defaults?.set(hidden, forKey: Self.hiddenDefaultsKey)
        if isEnabled && installStatusItems {
            applyAppearance()
        }
        if hidden || !isEnabled || autoRehideSeconds == 0 {
            cancelAutoRehide()
        } else {
            scheduleAutoRehide()
        }
    }

    /// Unconditionally removes both status items and cancels any pending timer without modifying persisted prefs.
    func stop() {
        cancelAutoRehide()
        removeStatusItems()
    }

    private func scheduleAutoRehide() {
        cancelAutoRehide()
        let delay = autoRehideSeconds
        guard delay > 0, isEnabled, !iconsHidden else { return }
        autoRehideTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.isEnabled, !self.iconsHidden, self.autoRehideSeconds > 0 else { return }
                self.autoRehideTask = nil
                self.setHidden(true)
            }
        }
    }

    private func cancelAutoRehide() {
        autoRehideTask?.cancel()
        autoRehideTask = nil
    }

    private func ensureStatusItemsInstalled() {
        guard chevronItem == nil || separatorItem == nil else { return }
        removeStatusItems()

        // Create the separator first so the chevron appears to its right in the menu bar.
        let separator = NSStatusBar.system.statusItem(withLength: Self.separatorLength(isHidden: iconsHidden))
        separator.autosaveName = "com.dynamicpill.menubar.separator"
        separator.isVisible = true
        if let button = separator.button {
            button.title = ""
            button.isEnabled = false
            button.toolTip = "Command-drag menu bar icons to the left of this divider to hide them"
            button.setAccessibilityLabel("Menu bar icon separator")
        }

        let target = MenuBarSeparatorActionTarget { [weak self] in
            self?.toggleHidden()
        }
        let chevron = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        chevron.autosaveName = "com.dynamicpill.menubar.chevron"
        chevron.isVisible = true
        if let button = chevron.button {
            button.target = target
            button.action = #selector(MenuBarSeparatorActionTarget.invoke)
            button.imagePosition = .imageOnly
        }

        toggleTarget = target
        separatorItem = separator
        chevronItem = chevron
    }

    private func applyAppearance() {
        separatorItem?.length = Self.separatorLength(isHidden: iconsHidden)
        if let sepButton = separatorItem?.button {
            if iconsHidden {
                sepButton.image = nil
                sepButton.title = ""
            } else {
                sepButton.image = makeHairlineImage()
                sepButton.title = ""
            }
        }
        if let chevButton = chevronItem?.button {
            let symbolName = iconsHidden ? "chevron.left" : "chevron.right"
            let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: iconsHidden ? "Show hidden menu bar icons" : "Hide menu bar icons")
            let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            chevButton.image = image?.withSymbolConfiguration(config)
            chevButton.image?.isTemplate = true
            chevButton.toolTip = iconsHidden ? "Show hidden menu bar icons" : "Hide menu bar icons"
            chevButton.setAccessibilityLabel(iconsHidden ? "Show hidden menu bar icons" : "Hide menu bar icons")
        }
    }

    private func makeHairlineImage() -> NSImage {
        let size = NSSize(width: 10, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.withAlphaComponent(0.35).setFill()
            NSRect(x: (rect.width - 1.0) * 0.5, y: 4, width: 1.0, height: rect.height - 8).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func removeStatusItems() {
        if let chevron = chevronItem {
            NSStatusBar.system.removeStatusItem(chevron)
            chevronItem = nil
        }
        if let separator = separatorItem {
            NSStatusBar.system.removeStatusItem(separator)
            separatorItem = nil
        }
        toggleTarget = nil
    }
}

@MainActor
private final class MenuBarSeparatorActionTarget: NSObject {
    private let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init()
    }

    @objc func invoke() {
        handler()
    }
}
