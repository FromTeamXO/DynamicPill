import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
public final class GlobalHotKeyCenter {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onPressed: (() -> Void)?
    private static weak var activeCenter: GlobalHotKeyCenter?

    public private(set) var currentShortcut: ShortcutSpec?
    public private(set) var registrationFailed = false

    public init() {}

    public func register(shortcut: ShortcutSpec, handler: @escaping @MainActor () -> Void) -> Bool {
        unregister()
        onPressed = handler
        currentShortcut = shortcut
        Self.activeCenter = self

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, _, _ in
            Task { @MainActor in
                GlobalHotKeyCenter.activeCenter?.onPressed?()
            }
            return noErr
        }

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        guard installStatus == noErr else {
            registrationFailed = true
            return false
        }

        let signature = OSType(0x44504C4C) // 'DPLL'
        let hotKeyID = EventHotKeyID(signature: signature, id: 1)
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        registrationFailed = (status != noErr)
        return !registrationFailed
    }

    public func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
        onPressed = nil
    }
}

private final class CommandPalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CommandPaletteController: ObservableObject {
    @Published var query = ""
    @Published var selectedIndex = 0
    @Published private(set) var isVisible = false
    @Published private(set) var actions: [WorkspaceAction] = []

    private let model: ActivityModel
    private let hostCallbacks: () -> WorkspaceActionRegistry.HostCallbacks
    private var panel: CommandPalettePanel?
    private var keyMonitor: Any?
    private var outsideClickMonitor: Any?

    init(
        model: ActivityModel,
        hostCallbacks: @escaping () -> WorkspaceActionRegistry.HostCallbacks
    ) {
        self.model = model
        self.hostCallbacks = hostCallbacks
    }

    public var filteredActions: [WorkspaceAction] {
        WorkspaceActionRegistry.filter(actions: actions, query: query)
    }

    public func toggle(on screen: NSScreen? = nil) {
        if isVisible {
            hide()
        } else {
            show(on: screen)
        }
    }

    public func show(on screen: NSScreen? = nil) {
        actions = WorkspaceActionRegistry.actions(for: model, host: hostCallbacks())
        query = ""
        selectedIndex = 0
        isVisible = true
        model.isCommandEntryActive = true

        let targetScreen = screen ?? resolveTargetScreen()
        let panel = ensurePanel()
        let width: CGFloat = 460
        let height: CGFloat = 380
        let frame: CGRect
        if let targetScreen {
            let vf = targetScreen.visibleFrame
            frame = CGRect(
                x: (vf.midX - width / 2).rounded(),
                y: (vf.maxY - height - 96).rounded(),
                width: width,
                height: height
            )
        } else {
            frame = CGRect(x: 0, y: 0, width: width, height: height)
        }

        panel.setFrame(frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installMonitors()
    }

    public func hide() {
        guard isVisible || panel?.isVisible == true else { return }
        isVisible = false
        model.isCommandEntryActive = false
        panel?.orderOut(nil)
        removeMonitors()
    }

    public func moveSelection(_ delta: Int) {
        let count = filteredActions.count
        guard count > 0 else {
            selectedIndex = 0
            return
        }
        selectedIndex = (selectedIndex + delta + count) % count
    }

    public func executeSelected() {
        let list = filteredActions
        guard list.indices.contains(selectedIndex) else { return }
        execute(list[selectedIndex])
    }

    public func execute(_ action: WorkspaceAction) {
        guard action.isEnabled else { return }
        hide()
        action.handler()
    }

    private func resolveTargetScreen() -> NSScreen? {
        let displays = DisplayResolver.connectedDisplays()
        let resolved = DisplayResolver.resolve(
            displays: displays,
            selection: model.workspace.displaySelection,
            preferredID: model.workspace.preferredDisplayID
        )
        if let first = resolved.first, let screen = DisplayResolver.screen(for: first.id) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func ensurePanel() -> CommandPalettePanel {
        if let panel { return panel }
        let created = CommandPalettePanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 380),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isOpaque = false
        created.backgroundColor = .clear
        created.level = .statusBar
        created.hasShadow = true
        created.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        created.contentView = NSHostingView(rootView: CommandPaletteView(controller: self))
        self.panel = created
        return created
    }

    private func installMonitors() {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            switch event.keyCode {
            case 53: // Escape
                self.hide()
                return nil
            case 125: // Down arrow
                self.moveSelection(1)
                return nil
            case 126: // Up arrow
                self.moveSelection(-1)
                return nil
            case 36, 76: // Return / Enter
                self.executeSelected()
                return nil
            default:
                return event
            }
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.hide()
            }
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }
}

private struct CommandPaletteView: View {
    @ObservedObject var controller: CommandPaletteController
    @FocusState private var searchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let items = controller.filteredActions
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField("Search actions, modules, controls…", text: $controller.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .focused($searchFocused)
                    .accessibilityLabel("Command palette search")
                    .onChange(of: controller.query) { _, _ in
                        controller.selectedIndex = 0
                    }
                Button {
                    controller.hide()
                } label: {
                    Text("ESC")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close command palette")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().opacity(0.35)

            if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                    Text("No matching commands")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, action in
                                CommandPaletteRow(
                                    action: action,
                                    isSelected: index == controller.selectedIndex,
                                    onSelect: { controller.execute(action) }
                                )
                                .id(action.id)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: controller.selectedIndex) { _, newIndex in
                        guard items.indices.contains(newIndex) else { return }
                        if reduceMotion {
                            proxy.scrollTo(items[newIndex].id, anchor: .center)
                        } else {
                            withAnimation(.easeOut(duration: 0.12)) {
                                proxy.scrollTo(items[newIndex].id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .frame(width: 460, height: 380)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
        )
        .environment(\.colorScheme, .dark)
        .onAppear { searchFocused = true }
    }
}

private struct CommandPaletteRow: View {
    let action: WorkspaceAction
    let isSelected: Bool
    let onSelect: () -> Void

    private var detailText: String? {
        if action.isEnabled { return action.subtitle }
        return action.disabledReason ?? action.subtitle
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(action.isEnabled ? Color.white.opacity(0.9) : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(action.isEnabled ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    if let detail = detailText {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(action.isEnabled ? Color.secondary : Color.orange.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let module = action.moduleID {
                    Text(module.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.06), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                isSelected ? Color.accentColor.opacity(0.30) : Color.clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!action.isEnabled)
        .accessibilityLabel(action.title)
        .accessibilityHint(action.isEnabled ? (action.subtitle ?? "") : (action.disabledReason ?? "Unavailable"))
    }
}
