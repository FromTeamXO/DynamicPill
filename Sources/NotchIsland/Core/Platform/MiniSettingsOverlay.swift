import AppKit
import SwiftUI

private final class MiniSettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Compact Obsidian Titanium quick-settings card triggered by 2-tap (default) on the Notch or Pill.
/// Offers one-tap toggles for the most-used controls plus quick launchers for Camera Mirror,
/// Teleprompter, and Full Settings without opening the full window.
@MainActor
final class MiniSettingsOverlayController {
    static let panelSize = CGSize(width: 316, height: 248)

    nonisolated(unsafe) private var panel: MiniSettingsPanel?
    private var outsideClickMonitor: Any?
    private var keyMonitor: Any?
    private(set) var isVisible = false

    deinit {
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { existing.orderOut(nil) }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { existing.orderOut(nil) }
            }
        }
    }

    func toggle(model: ActivityModel, on screen: NSScreen, anchorRect: CGRect) {
        if isVisible {
            hide()
        } else {
            show(model: model, on: screen, anchorRect: anchorRect)
        }
    }

    func show(model: ActivityModel, on screen: NSScreen, anchorRect: CGRect) {
        model.onDismissActiveHost?()
        let size = Self.panelSize
        let visible = screen.visibleFrame
        let rawX = anchorRect.midX - size.width * 0.5
        let x = min(max(rawX, visible.minX + 10), max(visible.minX + 10, visible.maxX - size.width - 10)).rounded()
        let y = max(visible.minY + 10, anchorRect.minY - 8 - size.height).rounded()
        let frame = CGRect(x: x, y: y, width: size.width, height: size.height)

        let target = ensurePanel(model: model, frame: frame)
        target.setFrame(frame, display: true)
        target.makeKeyAndOrderFront(nil)
        isVisible = true
        installMonitors()
    }

    func hide() {
        removeMonitors()
        isVisible = false
        panel?.orderOut(nil)
    }

    private func ensurePanel(model: ActivityModel, frame: CGRect) -> MiniSettingsPanel {
        if let panel { return panel }
        let p = MiniSettingsPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
        p.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        let root = MiniSettingsCardView(
            model: model,
            workspace: model.workspace,
            keepAwake: model.keepAwake,
            meetingKit: model.meetingKit,
            onClose: { [weak self] in self?.hide() }
        )
        p.contentView = NSHostingView(rootView: root)
        self.panel = p
        return p
    }

    private func installMonitors() {
        removeMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                if !panel.frame.contains(NSEvent.mouseLocation) {
                    self.hide()
                }
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if event.keyCode == 53 {
                self.hide()
                return nil
            }
            return event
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

private struct MiniSettingsCardView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var meetingKit: MeetingSurvivalController
    let onClose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PremiumPalette.pearl)
                Text("Mini Settings")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }

            HStack(spacing: 6) {
                ForEach(PresentationMode.allCases) { mode in
                    let selected = workspace.presentationMode == mode
                    Button {
                        model.haptics.perform(.alignment)
                        workspace.setPresentationMode(mode)
                    } label: {
                        Text(mode.shortTitle)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(selected ? PremiumPalette.obsidianBottom : PremiumPalette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(selected ? PremiumPalette.pearl : Color.white.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                miniToggleTile(
                    title: "Music Wave",
                    symbol: "waveform",
                    isOn: workspace.underNotchWaveformEnabled
                ) { workspace.setUnderNotchWaveformEnabled(!workspace.underNotchWaveformEnabled) }

                miniToggleTile(
                    title: "Play Alerts",
                    symbol: "playpause.fill",
                    isOn: workspace.playbackStateAlertsEnabled
                ) { workspace.setPlaybackStateAlertsEnabled(!workspace.playbackStateAlertsEnabled) }

                miniToggleTile(
                    title: "Keep Awake",
                    symbol: "cup.and.saucer.fill",
                    isOn: keepAwake.isActive
                ) { keepAwake.toggle() }

                miniToggleTile(
                    title: meetingKit.isMicMuted ? "Mic Muted" : "Mute Mic",
                    symbol: meetingKit.isMicMuted ? "mic.slash.fill" : "mic.fill",
                    isOn: meetingKit.isMicMuted,
                    activeTint: PremiumPalette.rose
                ) { _ = meetingKit.toggleMicMute() }
            }

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.6)

            HStack(spacing: 6) {
                quickPill("Mirror", symbol: "web.camera.fill") {
                    onClose()
                    model.cameraMirror.toggle()
                }
                quickPill("Prompter", symbol: "text.justify.left") {
                    onClose()
                    model.teleprompter.toggleVisibility()
                }
                quickPill("Full…", symbol: "gearshape.fill") {
                    onClose()
                    SettingsWindow.shared.show(model)
                }
            }
        }
        .padding(14)
        .frame(width: MiniSettingsOverlayController.panelSize.width, height: MiniSettingsOverlayController.panelSize.height)
        .background {
            ObsidianTitaniumSurface(
                tint: PremiumPalette.slateBlue,
                tintStrength: 0.14,
                cornerRadius: 22,
                lineWidth: 0.7
            )
        }
        .clipShape(shape)
        .environment(\.colorScheme, .dark)
    }

    private func miniToggleTile(
        title: String,
        symbol: String,
        isOn: Bool,
        activeTint: Color = PremiumPalette.sage,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            model.haptics.perform(.generic)
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isOn ? activeTint : PremiumPalette.inkTertiary)
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(isOn ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Circle()
                    .fill(isOn ? activeTint : Color.white.opacity(0.16))
                    .frame(width: 6, height: 6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isOn ? activeTint.opacity(0.12) : PremiumPalette.cardRecessed)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(isOn ? activeTint.opacity(0.36) : PremiumPalette.cardStroke, lineWidth: 0.55)
                    )
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    private func quickPill(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            model.haptics.perform(.alignment)
            action()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.90))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
            .background(
                Capsule(style: .continuous)
                    .fill(PremiumPalette.cardRecessed)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.55))
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}
