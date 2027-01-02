import AppKit
import SwiftUI

private final class DetachedTabPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class DetachedTabHost: NSObject {
    private struct Entry {
        let moduleID: WorkspaceModuleID
        let tab: ActivityTab
        let item: NSStatusItem
        let panel: DetachedTabPanel
        var isPinned = false
    }

    private let model: ActivityModel
    private let levels: MusicLevels
    private var entries: [WorkspaceModuleID: Entry] = [:]
    nonisolated(unsafe) private var outsideClickMonitor: Any?
    nonisolated(unsafe) private var keyMonitor: Any?

    init(model: ActivityModel, levels: MusicLevels) {
        self.model = model
        self.levels = levels
        super.init()
    }

    deinit {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    func sync(detached: [WorkspaceModuleID]) {
        let desired = detached.filter { $0.hasExpandedTab && model.workspace.isEnabled($0) }
        let desiredSet = Set(desired)

        // Remove stale entries.
        let toRemove = entries.keys.filter { !desiredSet.contains($0) }
        for id in toRemove {
            removeEntry(for: id)
        }

        // Add missing entries.
        for id in desired where entries[id] == nil {
            guard let tab = ActivityTab.allCases.first(where: { $0.moduleID == id }) else { continue }
            entries[id] = makeEntry(moduleID: id, tab: tab)
        }

        if !hasVisiblePanel {
            removeMonitors()
        }
    }

    func stopAll() {
        removeMonitors()
        for id in Array(entries.keys) {
            removeEntry(for: id)
        }
    }

    func toggle(_ moduleID: WorkspaceModuleID) {
        guard let entry = entries[moduleID] else { return }
        if entry.panel.isVisible {
            hide(moduleID)
        } else {
            show(moduleID)
        }
    }

    private func show(_ moduleID: WorkspaceModuleID) {
        // Hide any other open detached panels first so only one popup steals focus.
        for id in entries.keys where id != moduleID {
            hide(id)
        }
        guard let entry = entries[moduleID],
              let button = entry.item.button,
              let anchorWindow = button.window else { return }

        let hosting = entry.panel.contentView as? NSHostingView<AnyView>
        hosting?.layoutSubtreeIfNeeded()
        let fitted = hosting?.fittingSize ?? CGSize(width: 340, height: 280)
        let width = max(300, min(460, ceil(fitted.width)))
        let height = max(160, min(620, ceil(fitted.height)))
        let screenFrame = (anchorWindow.screen ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let anchorCenter = anchorWindow.convertToScreen(button.convert(button.bounds, to: nil)).midX
        let x = min(max(round(anchorCenter - width / 2), screenFrame.minX + 8), screenFrame.maxX - width - 8)
        let y = max(screenFrame.minY + 8, round(anchorWindow.frame.minY - 6 - height))

        entry.panel.setFrame(CGRect(x: x, y: y, width: width, height: height), display: true)
        entry.panel.makeKeyAndOrderFront(nil)
        installMonitorsIfNeeded()
    }

    private func hide(_ moduleID: WorkspaceModuleID) {
        guard var entry = entries[moduleID] else { return }
        entry.panel.orderOut(nil)
        entry.isPinned = false
        entry.panel.level = .popUpMenu
        entry.panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        entries[moduleID] = entry
        if !hasVisiblePanel {
            removeMonitors()
        }
    }

    private func setPinned(_ pinned: Bool, for moduleID: WorkspaceModuleID) {
        guard var entry = entries[moduleID] else { return }
        entry.isPinned = pinned
        if pinned {
            entry.panel.level = .floating
            entry.panel.collectionBehavior = [.moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        } else {
            entry.panel.level = .popUpMenu
            entry.panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        }
        entries[moduleID] = entry
    }

    private func makeEntry(moduleID: WorkspaceModuleID, tab: ActivityTab) -> Entry {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "NotchIsland.Detached.\(moduleID.rawValue)"
        if let button = item.button {
            button.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            button.toolTip = "\(tab.title) (Detached)"
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
        }

        let panel = DetachedTabPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 280),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)

        let view = DetachedTabContent(
            tab: tab,
            model: model,
            levels: levels,
            pinTray: { [weak self] in self?.setPinned(true, for: moduleID) },
            onReattach: { [weak self] in self?.model.workspace.setDetached(false, for: moduleID) }
        )
        panel.contentView = NSHostingView(rootView: AnyView(view))
        return Entry(moduleID: moduleID, tab: tab, item: item, panel: panel)
    }

    private func removeEntry(for moduleID: WorkspaceModuleID) {
        guard let entry = entries.removeValue(forKey: moduleID) else { return }
        entry.panel.orderOut(nil)
        NSStatusBar.system.removeStatusItem(entry.item)
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let match = entries.values.first(where: { $0.item.button === sender }) else { return }
        toggle(match.moduleID)
    }

    private var hasVisiblePanel: Bool {
        entries.values.contains { $0.panel.isVisible }
    }

    private func installMonitorsIfNeeded() {
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let mouse = NSEvent.mouseLocation
                    for (id, entry) in self.entries where entry.panel.isVisible && !entry.isPinned {
                        let inPanel = entry.panel.frame.contains(mouse)
                        let inButton = entry.item.button?.window?.frame.contains(mouse) == true
                        if !inPanel && !inButton {
                            self.hide(id)
                        }
                    }
                }
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let consumed = MainActor.assumeIsolated {
                    guard let self, event.keyCode == 53 else { return false }
                    var closedAny = false
                    for (id, entry) in self.entries where entry.panel.isVisible {
                        self.hide(id)
                        closedAny = true
                    }
                    return closedAny
                }
                return consumed ? nil : event
            }
        }
    }

    private func removeMonitors() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
