import AppKit
import SwiftUI

private final class BluetoothAlertPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a single reusable borderless Liquid Glass popup directly beneath the notch
/// whenever a Bluetooth audio device connects or updates its battery level.
/// Immediately orders out when hidden so steady-state CPU overhead stays at 0%.
@MainActor
final class BluetoothAlertOverlayController {
    static let preferredSize = CGSize(width: 248, height: 56)

    nonisolated(unsafe) private var panel: BluetoothAlertPanel?
    private let state = BluetoothAlertState()
    private var onTapHandler: (@MainActor () -> Void)?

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
                existing.orderOut(nil)
            }
        }
    }

    func show(
        connection: HeadphoneConnection,
        on display: DisplayInfo,
        capsuleRect: CGRect,
        onTap: @escaping @MainActor () -> Void
    ) {
        onTapHandler = onTap
        let size = Self.preferredSize
        let rawX = (capsuleRect.midX - size.width / 2).rounded()
        let minX = display.frame.minX + 8
        let maxX = max(minX, display.frame.maxX - size.width - 8)
        let x = min(max(rawX, minX), maxX)
        let y = max(display.visibleFrame.minY + 8, (capsuleRect.minY - size.height - 8).rounded())
        let frame = CGRect(x: x, y: y, width: size.width, height: size.height)

        let targetPanel = ensurePanel(frame: frame)
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }

        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        state.connection = connection
        if !targetPanel.isVisible {
            state.isPresented = reduced
            targetPanel.orderFrontRegardless()
            if !reduced {
                Task { @MainActor [weak self] in
                    self?.state.isPresented = true
                }
            }
        } else {
            state.isPresented = true
        }
    }

    func hide() {
        state.isPresented = false
        panel?.orderOut(nil)
    }

    private func ensurePanel(frame: CGRect) -> BluetoothAlertPanel {
        if let panel { return panel }
        let newPanel = BluetoothAlertPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.ignoresMouseEvents = false
        newPanel.isMovable = false
        newPanel.hidesOnDeactivate = false
        newPanel.isReleasedWhenClosed = false
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
        newPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let root = BluetoothAlertCardView(state: state) { [weak self] in
            self?.onTapHandler?()
        }
        newPanel.contentView = NSHostingView(rootView: root)
        self.panel = newPanel
        return newPanel
    }
}

@MainActor
private final class BluetoothAlertState: ObservableObject {
    @Published var connection: HeadphoneConnection?
    @Published var isPresented = false
}

private struct BluetoothAlertCardView: View {
    @ObservedObject var state: BluetoothAlertState
    let onTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if let connection = state.connection {
            HStack(spacing: 11) {
                ZStack {
                    Circle()
                        .fill(Color.cyan.opacity(0.16))
                        .overlay(
                            Circle().strokeBorder(
                                LinearGradient(
                                    colors: [Color.cyan.opacity(0.75), Color.mint.opacity(0.35)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                        )
                    Image(systemName: symbol(for: connection.name))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 34, height: 34)

                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.96))
                        .lineLimit(1)
                    Text("Connected")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                }

                Spacer(minLength: 4)

                if let battery = connection.battery {
                    let tint = batteryColor(battery)
                    HStack(spacing: 3.5) {
                        Image(systemName: batterySymbol(battery))
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("\(battery)%")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(tint.opacity(0.30), lineWidth: 0.6))
                } else {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 6, height: 6)
                        Text("BT")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.16), in: Capsule())
                }
            }
            .padding(.horizontal, 12)
            .frame(width: BluetoothAlertOverlayController.preferredSize.width,
                   height: BluetoothAlertOverlayController.preferredSize.height)
            .background(
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(Color.black.opacity(0.58)))
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), .white.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                    )
            )
            .clipShape(shape)
            .contentShape(shape)
            .opacity(state.isPresented || reduceMotion ? 1 : 0)
            .scaleEffect(state.isPresented || reduceMotion ? 1 : 0.88, anchor: .top)
            .offset(y: state.isPresented || reduceMotion ? 0 : -8)
            .animation(
                reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78),
                value: state.isPresented
            )
            .onTapGesture(perform: onTap)
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(connection.label)
            .accessibilityHint("Click to open Dynamic Pill")
        }
    }

    private func symbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods") { return "airpodspro" }
        if lower.contains("buds") { return "earbuds" }
        if lower.contains("speaker") || lower.contains("homepod") { return "speaker.wave.2.fill" }
        return "headphones"
    }

    private func batterySymbol(_ percent: Int) -> String {
        if percent > 50 { return "battery.100" }
        if percent > 20 { return "battery.50" }
        return "battery.25"
    }

    private func batteryColor(_ percent: Int) -> Color {
        if percent > 50 { return .green }
        if percent > 20 { return .yellow }
        return .red
    }
}
