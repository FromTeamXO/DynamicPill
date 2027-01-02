import AppKit
import SwiftUI

private final class WindowSnapZonePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class WindowSnapZoneOverlayState: ObservableObject {
    @Published var hoveredZone: WindowSnapZone?
}

/// Click-through Obsidian Titanium strip anchored beneath the notch while dragging near the top edge.
/// Immediately orders out when hidden so steady-state idle CPU stays at 0%.
@MainActor
final class WindowSnapZoneOverlayController {
    nonisolated(unsafe) private var panel: WindowSnapZonePanel?
    private let state = WindowSnapZoneOverlayState()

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
            let p = existing
            DispatchQueue.main.async {
                p.orderOut(nil)
            }
        }
    }

    func update(monitor: WindowDragSnapMonitor, on screen: NSScreen, capsuleRect: CGRect) {
        guard monitor.isEnabled, monitor.isDraggingNearNotch else {
            hide()
            return
        }

        if state.hoveredZone != monitor.hoveredZone {
            state.hoveredZone = monitor.hoveredZone
        }

        let frame = WindowDragSnapMonitor.overlayFrame(for: capsuleRect, in: screen.visibleFrame)
        let target = ensurePanel(frame: frame)
        if target.frame != frame {
            target.setFrame(frame, display: true)
        }
        if !target.isVisible {
            target.orderFrontRegardless()
        }
    }

    func hide() {
        state.hoveredZone = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel(frame: CGRect) -> WindowSnapZonePanel {
        if let panel { return panel }
        let newPanel = WindowSnapZonePanel(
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
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 4)
        newPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let host = NSHostingView(rootView: WindowSnapZoneStripView(state: state))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        newPanel.contentView = host
        self.panel = newPanel
        return newPanel
    }
}

private struct WindowSnapZoneStripView: View {
    @ObservedObject var state: WindowSnapZoneOverlayState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WindowSnapZone.allCases) { zone in
                let active = state.hoveredZone == zone
                VStack(spacing: 2.5) {
                    Image(systemName: zone.symbol)
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(Self.shortTitle(for: zone))
                        .font(.system(size: 9, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(active ? PremiumPalette.obsidianBottom : PremiumPalette.inkPrimary.opacity(0.84))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                    if active {
                        shape.fill(PremiumPalette.pearl)
                    } else {
                        shape.fill(PremiumPalette.cardRecessed)
                            .overlay(shape.strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                    }
                }
            }
        }
        .padding(5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ObsidianTitaniumSurface(
                tint: state.hoveredZone == nil ? nil : PremiumPalette.pearl,
                tintStrength: state.hoveredZone == nil ? 0 : 0.12,
                cornerRadius: 16,
                lineWidth: 0.65
            )
        }
        .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.82), value: state.hoveredZone)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func shortTitle(for zone: WindowSnapZone) -> String {
        switch zone {
        case .leftHalf: return "Left"
        case .rightHalf: return "Right"
        case .topHalf: return "Top"
        case .bottomHalf: return "Bottom"
        case .maximize: return "Max"
        case .center70: return "Center"
        }
    }
}
