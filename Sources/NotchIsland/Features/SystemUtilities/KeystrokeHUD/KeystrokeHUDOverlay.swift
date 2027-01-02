import AppKit
import Combine
import SwiftUI

private final class KeystrokeHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a click-through, non-activating Obsidian Titanium keycap HUD anchored near the bottom
/// of the active display during demos. Immediately orders out when empty, disabled, or in secure input.
/// Zero `.blur()`, zero `CIFilter`, zero `.shadow(radius:)`, zero `.mask`, 0% idle CPU when hidden.
@MainActor
final class KeystrokeHUDOverlayController {
    private static let panelHeight: CGFloat = 52
    private static let maxPanelWidth: CGFloat = 520

    nonisolated(unsafe) private var panel: KeystrokeHUDPanel?
    private weak var boundController: KeystrokeHUDController?
    private var cancellables: Set<AnyCancellable> = []
    private var lastScreen: NSScreen?

    init() {}

    deinit {
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                existing.orderOut(nil)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    existing.orderOut(nil)
                }
            }
        }
    }

    func update(controller: KeystrokeHUDController, on screen: NSScreen) {
        lastScreen = screen
        bindIfNeeded(controller: controller)

        guard controller.isEnabled,
              !controller.isSecureInputActive,
              !controller.recentKeys.isEmpty else {
            hide()
            return
        }

        let frame = resolvedFrame(on: screen)
        let targetPanel = ensurePanel(for: controller, frame: frame)
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }
        if !targetPanel.isVisible {
            targetPanel.orderFrontRegardless()
        }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func bindIfNeeded(controller: KeystrokeHUDController) {
        guard boundController !== controller else { return }
        cancellables.removeAll()
        boundController = controller
        if let existing = panel {
            existing.contentView = nil
        }

        Publishers.CombineLatest3(
            controller.$isEnabled,
            controller.$isSecureInputActive,
            controller.$recentKeys
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self, weak controller] enabled, secure, keys in
            guard let self, let controller else { return }
            if enabled && !secure && !keys.isEmpty, let screen = self.lastScreen {
                self.update(controller: controller, on: screen)
            } else {
                self.hide()
            }
        }
        .store(in: &cancellables)
    }

    private func resolvedFrame(on screen: NSScreen) -> CGRect {
        let visible = screen.visibleFrame
        let width = min(max(200, visible.width - 48), Self.maxPanelWidth)
        let height = Self.panelHeight
        let x = (visible.midX - width * 0.5).rounded()
        let y = (visible.minY + 44).rounded()
        return CGRect(x: x, y: y, width: width.rounded(), height: height)
    }

    private func ensurePanel(for controller: KeystrokeHUDController, frame: CGRect) -> KeystrokeHUDPanel {
        if let panel {
            if panel.contentView == nil {
                let host = NSHostingView(rootView: KeystrokeHUDOverlayView(controller: controller))
                host.sizingOptions = []
                host.wantsLayer = true
                host.frame = CGRect(origin: .zero, size: frame.size)
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
            }
            return panel
        }

        let newPanel = KeystrokeHUDPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.ignoresMouseEvents = true
        newPanel.isMovable = false
        newPanel.hidesOnDeactivate = false
        newPanel.isReleasedWhenClosed = false
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 3)
        newPanel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]

        let host = NSHostingView(rootView: KeystrokeHUDOverlayView(controller: controller))
        host.sizingOptions = []
        host.wantsLayer = true
        host.frame = CGRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        newPanel.contentView = host

        self.panel = newPanel
        return newPanel
    }
}

private struct KeystrokeHUDOverlayView: View {
    @ObservedObject var controller: KeystrokeHUDController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            ForEach(controller.recentKeys) { event in
                Text(event.label)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(event.isChord ? PremiumPalette.inkPrimary : PremiumPalette.pearl)
                    .lineLimit(1)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background {
                        ObsidianTitaniumSurface(
                            tint: event.isChord ? PremiumPalette.slateBlue : PremiumPalette.pearl,
                            tintStrength: event.isChord ? 0.16 : 0.05,
                            cornerRadius: 12,
                            lineWidth: 0.7
                        )
                    }
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.90))
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .animation(
            reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78),
            value: controller.recentKeys
        )
        .environment(\.colorScheme, .dark)
    }
}
