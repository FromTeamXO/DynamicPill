import AppKit
import SwiftUI

private final class BluetoothAlertPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a single reusable borderless Liquid Glass popup directly beneath the notch
/// whenever a Bluetooth audio device connects or updates its battery level.
/// Uses zero `.blur()` / `CIFilter` and immediately orders out when hidden (0% idle CPU).
@MainActor
final class BluetoothAlertOverlayController {
    static let preferredSize = CGSize(width: 292, height: 68)

    nonisolated(unsafe) private var panel: BluetoothAlertPanel?
    private let state = BluetoothAlertState()
    private var onTapHandler: (@MainActor () -> Void)?
    private var hideTask: Task<Void, Never>?

    init() {}

    deinit {
        hideTask?.cancel()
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
        hideTask?.cancel()
        hideTask = nil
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
            state.pulseToken &+= 1
            targetPanel.orderFrontRegardless()
            if !reduced {
                Task { @MainActor [weak self] in
                    self?.state.isPresented = true
                }
            }
        } else if !state.isPresented {
            state.pulseToken &+= 1
            state.isPresented = true
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        guard let panel, panel.isVisible else {
            state.isPresented = false
            return
        }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduced {
            state.isPresented = false
            panel.orderOut(nil)
            return
        }
        state.isPresented = false
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled, let self, !self.state.isPresented else { return }
            self.panel?.orderOut(nil)
            self.hideTask = nil
        }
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
    @Published var pulseToken = 0
}

private struct BluetoothAlertCardView: View {
    @ObservedObject var state: BluetoothAlertState
    let onTap: () -> Void
    @State private var isHovered = false
    @State private var ringExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if let connection = state.connection {
            let accent = accentColor(for: connection.name)
            let detailLine = detailSummary(for: connection.details)

            HStack(spacing: 12) {
                // Pulsing circular device badge (one-shot concentric rings on connect, 0% steady-state burn).
                ZStack {
                    if !reduceMotion {
                        Circle()
                            .stroke(accent.opacity(ringExpanded ? 0.0 : 0.55), lineWidth: 1.4)
                            .scaleEffect(ringExpanded ? 1.55 : 0.85)
                            .animation(.easeOut(duration: 0.72), value: ringExpanded)

                        Circle()
                            .stroke(accent.opacity(ringExpanded ? 0.0 : 0.36), lineWidth: 1.0)
                            .scaleEffect(ringExpanded ? 1.88 : 0.85)
                            .animation(.easeOut(duration: 0.92).delay(0.10), value: ringExpanded)
                    }

                    Circle()
                        .fill(accent.opacity(0.18))
                        .overlay(
                            Circle().strokeBorder(
                                LinearGradient(
                                    colors: [accent.opacity(0.85), Color.white.opacity(0.28)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                        )

                    Image(systemName: symbol(for: connection))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(connection.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.97))
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 6, height: 6)
                        Text("Connected")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                    }

                    if let detailLine {
                        Text(detailLine)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.56))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                // iOS-style circular battery gauge ring or glowing BT indicator.
                if let battery = connection.battery {
                    let tint = batteryColor(battery)
                    let fraction = CGFloat(min(100, max(0, battery))) / 100.0
                    ZStack {
                        Circle()
                            .stroke(tint.opacity(0.22), lineWidth: 3.0)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(tint, style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(battery)")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.95))
                    }
                    .frame(width: 34, height: 34)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "wave.3.right")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("BT")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(Color(red: 0.45, green: 0.78, blue: 1.0))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.blue.opacity(0.20), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color(red: 0.45, green: 0.78, blue: 1.0).opacity(0.35), lineWidth: 0.7))
                }
            }
            .padding(.horizontal, 13)
            .frame(
                width: BluetoothAlertOverlayController.preferredSize.width,
                height: BluetoothAlertOverlayController.preferredSize.height
            )
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(Color(red: 0.04, green: 0.05, blue: 0.08).opacity(0.72)))
                    .overlay(
                        shape.fill(
                            RadialGradient(
                                colors: [accent.opacity(0.22), .clear],
                                center: UnitPoint(x: 0.14, y: 0.50),
                                startRadius: 4,
                                endRadius: 118
                            )
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.38), .white.opacity(0.12), .white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                    )
            }
            .clipShape(shape)
            .contentShape(shape)
            .opacity(state.isPresented || reduceMotion ? 1 : 0)
            .scaleEffect(
                (state.isPresented || reduceMotion ? 1 : 0.86) * (isHovered && !reduceMotion ? 1.015 : 1.0),
                anchor: .top
            )
            .offset(y: state.isPresented || reduceMotion ? 0 : -10)
            .animation(
                reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.74),
                value: state.isPresented
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.80),
                value: isHovered
            )
            .onHover { hovering in
                isHovered = hovering
            }
            .onChange(of: state.pulseToken) { _, _ in
                triggerPulse()
            }
            .onAppear {
                triggerPulse()
            }
            .onTapGesture(perform: onTap)
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(connection.label)
            .accessibilityHint("Click to open Dynamic Pill")
        }
    }

    private func triggerPulse() {
        guard !reduceMotion else { return }
        ringExpanded = false
        Task { @MainActor in
            await Task.yield()
            ringExpanded = true
        }
    }

    private func symbol(for connection: HeadphoneConnection) -> String {
        let lower = connection.name.lowercased()
        if lower.contains("speaker") || lower.contains("homepod") {
            return "speaker.wave.2.fill"
        }
        return connection.symbol
    }

    private func accentColor(for name: String) -> Color {
        let lower = name.lowercased()
        if lower.contains("airpods") || lower.contains("buds") {
            return .mint
        }
        if lower.contains("speaker") || lower.contains("homepod") {
            return Color(red: 0.25, green: 0.72, blue: 1.0)
        }
        return .cyan
    }

    private func batteryColor(_ percent: Int) -> Color {
        if percent > 50 { return Color(red: 0.22, green: 0.86, blue: 0.48) }
        if percent > 20 { return Color(red: 1.0, green: 0.74, blue: 0.18) }
        return Color(red: 1.0, green: 0.36, blue: 0.34)
    }

    private func detailSummary(for details: BudsLevels?) -> String? {
        guard let details else { return nil }
        var parts: [String] = []
        if let left = details.left { parts.append("L \(left)%") }
        if let right = details.right { parts.append("R \(right)%") }
        if let enclosure = details.enclosure { parts.append("Case \(enclosure)%") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }
}
