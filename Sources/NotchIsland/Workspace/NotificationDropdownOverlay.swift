import AppKit
import SwiftUI

struct NotificationDropdownPayload: Equatable {
    let id: String
    let iconName: String
    let iconColor: Color
    let artwork: NSImage?
    let title: String
    let subtitle: String?
    let badgeText: String?
    let badgeColor: Color
    let batteryPercent: Int?
    let progress: Double?

    init(
        id: String,
        iconName: String,
        iconColor: Color = .white,
        artwork: NSImage? = nil,
        title: String,
        subtitle: String? = nil,
        badgeText: String? = nil,
        badgeColor: Color = .secondary,
        batteryPercent: Int? = nil,
        progress: Double? = nil
    ) {
        self.id = id
        self.iconName = iconName
        self.iconColor = iconColor
        self.artwork = artwork
        self.title = title
        self.subtitle = subtitle
        self.badgeText = badgeText
        self.badgeColor = badgeColor
        self.batteryPercent = batteryPercent
        self.progress = progress
    }

    var preferredCardHeight: CGFloat {
        if artwork != nil { return 56 }
        if progress != nil { return 42 }
        if batteryPercent != nil || subtitle != nil { return 54 }
        return 48
    }

    var preferredCardWidth: CGFloat {
        if artwork != nil { return 288 }
        if progress != nil { return 262 }
        if batteryPercent != nil { return 282 }
        return 268
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id
            && lhs.iconName == rhs.iconName
            && lhs.iconColor == rhs.iconColor
            && lhs.artwork === rhs.artwork
            && lhs.title == rhs.title
            && lhs.subtitle == rhs.subtitle
            && lhs.badgeText == rhs.badgeText
            && lhs.badgeColor == rhs.badgeColor
            && lhs.batteryPercent == rhs.batteryPercent
            && lhs.progress == rhs.progress
    }
}

private final class NotificationDropdownPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotificationDropdownState: ObservableObject {
    @Published var payload: NotificationDropdownPayload?
    @Published var isPresented: Bool = false
    @Published var pulseToken: Int = 0
    @Published var bottomPadding: CGFloat = 8
    var onTap: (() -> Void)?
}

@MainActor
final class NotificationDropdownOverlayController {
    nonisolated(unsafe) private var panel: NotificationDropdownPanel?
    private let state = NotificationDropdownState()
    private var hideTask: Task<Void, Never>?
    private var orderOutTask: Task<Void, Never>?
    private var presentTask: Task<Void, Never>?
    private(set) var currentPayloadID: String?
    private(set) var isVisible: Bool = false

    deinit {
        hideTask?.cancel()
        orderOutTask?.cancel()
        presentTask?.cancel()
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { existing.orderOut(nil) }
        } else {
            DispatchQueue.main.async { existing.orderOut(nil) }
        }
    }

    func show(
        payload: NotificationDropdownPayload,
        on screen: NSScreen,
        capsuleRect: CGRect,
        verticalGap: CGFloat = 9,
        autoHideAfter duration: TimeInterval? = 2.6,
        onTap: (() -> Void)? = nil
    ) {
        hideTask?.cancel()
        hideTask = nil
        orderOutTask?.cancel()
        orderOutTask = nil
        presentTask?.cancel()
        presentTask = nil

        let cardWidth = payload.preferredCardWidth
        let cardHeight = payload.preferredCardHeight
        let topPadding: CGFloat = 20
        let bottomPadding: CGFloat = 8

        let originX = min(
            max((capsuleRect.midX - cardWidth / 2).rounded(), screen.frame.minX + 12),
            screen.frame.maxX - cardWidth - 12
        )
        let originY = max(
            screen.visibleFrame.minY + 8,
            (capsuleRect.minY - verticalGap - cardHeight - bottomPadding).rounded()
        )
        let frame = CGRect(
            x: originX,
            y: originY,
            width: cardWidth,
            height: cardHeight + topPadding + bottomPadding
        )

        let wasVisible = isVisible
        state.payload = payload
        state.bottomPadding = bottomPadding
        state.onTap = onTap

        let targetPanel = ensurePanel(frame: frame)
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }

        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        currentPayloadID = payload.id
        isVisible = true

        if !wasVisible {
            state.isPresented = reduced
            state.pulseToken &+= 1
            targetPanel.orderFrontRegardless()
            if !reduced {
                presentTask = Task { @MainActor [weak self] in
                    await Task.yield()
                    guard !Task.isCancelled, let self, self.isVisible else { return }
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.74)) {
                        self.state.isPresented = true
                    }
                    self.presentTask = nil
                }
            }
        } else if !state.isPresented {
            state.pulseToken &+= 1
            if reduced {
                state.isPresented = true
            } else {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    state.isPresented = true
                }
            }
        }

        if let duration, duration > 0 {
            hideTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(duration))
                guard !Task.isCancelled, let self else { return }
                self.hide()
            }
        }
    }

    func updateArtworkIfMatching(id: String, artwork: NSImage, accent: Color? = nil) {
        guard isVisible, currentPayloadID == id, let existing = state.payload else { return }
        guard existing.artwork !== artwork else { return }
        state.payload = NotificationDropdownPayload(
            id: existing.id,
            iconName: existing.iconName,
            iconColor: accent ?? existing.iconColor,
            artwork: artwork,
            title: existing.title,
            subtitle: existing.subtitle,
            badgeText: existing.badgeText,
            badgeColor: accent ?? existing.badgeColor,
            batteryPercent: existing.batteryPercent,
            progress: existing.progress
        )
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        presentTask?.cancel()
        presentTask = nil
        currentPayloadID = nil
        guard isVisible else { return }
        isVisible = false

        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduced {
            state.isPresented = false
            panel?.orderOut(nil)
            return
        }

        withAnimation(.spring(response: 0.22, dampingFraction: 0.90)) {
            state.isPresented = false
        }

        orderOutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, !self.isVisible else { return }
            self.panel?.orderOut(nil)
            self.orderOutTask = nil
        }
    }

    private func ensurePanel(frame: CGRect) -> NotificationDropdownPanel {
        if let panel { return panel }
        let p = NotificationDropdownPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = false
        p.isMovable = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.contentView = NSHostingView(rootView: NotificationDropdownHostView(state: state))
        self.panel = p
        return p
    }
}

private struct NotificationDropdownHostView: View {
    @ObservedObject var state: NotificationDropdownState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if let payload = state.payload {
                NotificationDropdownCardView(
                    payload: payload,
                    pulseToken: state.pulseToken,
                    onTap: { state.onTap?() }
                )
                .frame(width: payload.preferredCardWidth, height: payload.preferredCardHeight)
                .scaleEffect(
                    x: state.isPresented || reduceMotion ? 1.0 : 0.68,
                    y: state.isPresented || reduceMotion ? 1.0 : 0.48,
                    anchor: .top
                )
                .offset(y: state.isPresented || reduceMotion ? 0 : -14)
                .opacity(state.isPresented ? 1.0 : 0.0)
            }
            Color.clear.frame(height: state.bottomPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }
}

struct NotificationDropdownCardView: View {
    let payload: NotificationDropdownPayload
    let pulseToken: Int
    let onTap: () -> Void

    @State private var isHovered = false
    @State private var ringExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = Capsule(style: .continuous)
        let accent = resolvedAccent(payload.iconColor)

        Button(action: onTap) {
            Group {
                if let progress = payload.progress {
                    levelHUDContent(progress: progress, accent: accent)
                } else {
                    standardPillContent(accent: accent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    shape.fill(Color.black.opacity(0.97))

                    // Quiet ambient aurora wash anchored behind the leading badge/artwork.
                    shape.fill(
                        RadialGradient(
                            colors: [accent.opacity(isHovered ? 0.24 : 0.17), .clear],
                            center: UnitPoint(x: 0.12, y: 0.50),
                            startRadius: 2,
                            endRadius: 112
                        )
                    )

                    // Whisper-quiet vertical depth sheen.
                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.08), Color.clear, accent.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // Razor-thin Apple-style glass hairline.
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.30 : 0.20),
                                Color.white.opacity(0.06),
                                accent.opacity(isHovered ? 0.28 : 0.16)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.65
                    )
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.82), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: pulseToken) { _, _ in
            triggerPulse()
        }
        .onAppear {
            triggerPulse()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Click to open Dynamic Pill")
    }

    private func levelHUDContent(progress: Double, accent: Color) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let isMuted = clamped <= 0.001 && payload.iconName.hasPrefix("speaker.")
        let tint = isMuted ? Color.white.opacity(0.45) : accent

        return HStack(spacing: 12) {
            Image(systemName: payload.iconName)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isMuted ? .white.opacity(0.55) : .white)
                .frame(width: 22)

            GeometryReader { geo in
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.14))
                    .overlay(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [tint.opacity(0.88), Color.white.opacity(0.95)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: clamped == 0 ? 0 : max(4.5, geo.size.width * clamped))
                    }
            }
            .frame(height: 4.5)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: clamped)

            Text(payload.badgeText ?? "\(Int((clamped * 100).rounded()))%")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isMuted ? .white.opacity(0.60) : .white.opacity(0.92))
                .frame(minWidth: 38, alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }

    private func standardPillContent(accent: Color) -> some View {
        let isBluetoothConnected = payload.subtitle?.hasPrefix("Connected") == true
        return HStack(spacing: 11) {
            leadingBadge(accent: accent)

            VStack(alignment: .leading, spacing: 2) {
                Text(payload.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle = payload.subtitle, !subtitle.isEmpty {
                    HStack(spacing: 5) {
                        if isBluetoothConnected {
                            Circle()
                                .fill(Color(red: 0.22, green: 0.88, blue: 0.52))
                                .frame(width: 5.5, height: 5.5)
                        }
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingAccessory(accent: accent)
        }
        .padding(.leading, payload.artwork != nil ? 9 : 10)
        .padding(.trailing, 13)
    }

    @ViewBuilder
    private func leadingBadge(accent: Color) -> some View {
        if let artwork = payload.artwork {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.5)
                )
        } else {
            let size: CGFloat = payload.batteryPercent != nil ? 34 : 30
            ZStack {
                if !reduceMotion {
                    Circle()
                        .stroke(accent.opacity(ringExpanded ? 0.0 : 0.45), lineWidth: 1.1)
                        .scaleEffect(ringExpanded ? 1.52 : 0.86)
                        .animation(.easeOut(duration: 0.65), value: ringExpanded)
                }
                Circle()
                    .fill(accent.opacity(0.18))
                    .frame(width: size, height: size)
                    .overlay(
                        Circle()
                            .strokeBorder(accent.opacity(0.30), lineWidth: 0.6)
                    )
                Image(systemName: payload.iconName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func trailingAccessory(accent: Color) -> some View {
        if let battery = payload.batteryPercent {
            let tint = batteryColor(battery)
            let fraction = CGFloat(min(100, max(0, battery))) / 100.0
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.20), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(battery)")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.95))
            }
            .frame(width: 30, height: 30)
        } else if payload.artwork != nil {
            HStack(spacing: 2.2) {
                Capsule().fill(accent.opacity(0.85)).frame(width: 2.4, height: 8)
                Capsule().fill(Color.white.opacity(0.95)).frame(width: 2.4, height: 14)
                Capsule().fill(accent.opacity(0.90)).frame(width: 2.4, height: 10)
            }
            .padding(.trailing, 3)
            .accessibilityHidden(true)
        } else if let badge = payload.badgeText, !badge.isEmpty {
            Text(badge)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent.opacity(0.96))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(accent.opacity(0.14))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(accent.opacity(0.26), lineWidth: 0.6)
                        )
                )
        }
    }

    private func triggerPulse() {
        guard !reduceMotion, payload.artwork == nil, payload.progress == nil else { return }
        ringExpanded = false
        Task { @MainActor in
            await Task.yield()
            ringExpanded = true
        }
    }

    private func resolvedAccent(_ raw: Color) -> Color {
        guard let rgb = NSColor(raw).usingColorSpace(.sRGB) else { return .cyan }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.08 { return .white }
        return Color(hue: Double(h), saturation: Double(max(0.60, s)), brightness: Double(max(0.88, b)))
    }

    private func batteryColor(_ percent: Int) -> Color {
        if percent > 50 { return Color(red: 0.22, green: 0.88, blue: 0.50) }
        if percent > 20 { return Color(red: 1.0, green: 0.75, blue: 0.20) }
        return Color(red: 1.0, green: 0.36, blue: 0.34)
    }

    private var accessibilityText: String {
        var parts = [payload.title]
        if let subtitle = payload.subtitle, !subtitle.isEmpty { parts.append(subtitle) }
        if let battery = payload.batteryPercent {
            parts.append("\(battery)%")
        } else if let badge = payload.badgeText, !badge.isEmpty {
            parts.append(badge)
        }
        return parts.joined(separator: ", ")
    }
}
