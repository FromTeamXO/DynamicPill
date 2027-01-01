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
        if artwork != nil { return 62 }
        if subtitle != nil || progress != nil { return 60 }
        return 52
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
        verticalGap: CGFloat = 10,
        autoHideAfter duration: TimeInterval? = 2.6,
        onTap: (() -> Void)? = nil
    ) {
        hideTask?.cancel()
        hideTask = nil
        orderOutTask?.cancel()
        orderOutTask = nil
        presentTask?.cancel()
        presentTask = nil

        let cardWidth: CGFloat = 292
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
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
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
                withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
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

        withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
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
                .frame(height: payload.preferredCardHeight)
                .scaleEffect(
                    x: state.isPresented || reduceMotion ? 1.0 : 0.88,
                    y: state.isPresented || reduceMotion ? 1.0 : 0.68,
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
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let accent = resolvedAccent(payload.iconColor)

        Button(action: onTap) {
            VStack(spacing: 7) {
                HStack(spacing: 11) {
                    leadingBadge(accent: accent)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(payload.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.97))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if let subtitle = payload.subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.62))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    trailingAccessory(accent: accent)
                }

                if let progress = payload.progress {
                    GeometryReader { geo in
                        let clamped = min(1.0, max(0.0, progress))
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.14))
                            .overlay(alignment: .leading) {
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [accent.opacity(0.92), Color.white.opacity(0.92)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(4, geo.size.width * clamped))
                            }
                    }
                    .frame(height: 3.5)
                    .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: progress)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    shape.fill(Color(red: 0.04, green: 0.05, blue: 0.075).opacity(0.96))

                    shape.fill(
                        RadialGradient(
                            colors: [accent.opacity(isHovered ? 0.28 : 0.20), .clear],
                            center: UnitPoint(x: 0.14, y: 0.50),
                            startRadius: 2,
                            endRadius: 120
                        )
                    )

                    shape.fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.10), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )

                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                accent.opacity(isHovered ? 0.54 : 0.36),
                                Color.white.opacity(isHovered ? 0.22 : 0.12),
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .scaleEffect(isHovered && !reduceMotion ? 1.012 : 1.0)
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

    @ViewBuilder
    private func leadingBadge(accent: Color) -> some View {
        if let artwork = payload.artwork {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.42), accent.opacity(0.28), Color.white.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.8
                        )
                )
        } else {
            ZStack {
                if !reduceMotion {
                    Circle()
                        .stroke(accent.opacity(ringExpanded ? 0.0 : 0.50), lineWidth: 1.3)
                        .scaleEffect(ringExpanded ? 1.48 : 0.86)
                        .animation(.easeOut(duration: 0.68), value: ringExpanded)
                }
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.24), accent.opacity(0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [accent.opacity(0.55), Color.white.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.85
                            )
                    )
                Image(systemName: payload.iconName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
        }
    }

    @ViewBuilder
    private func trailingAccessory(accent: Color) -> some View {
        if let battery = payload.batteryPercent {
            let tint = batteryColor(battery)
            let fraction = CGFloat(min(100, max(0, battery))) / 100.0
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.24), lineWidth: 2.8)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(battery)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.95))
            }
            .frame(width: 32, height: 32)
        } else if let badge = payload.badgeText, !badge.isEmpty {
            Text(badge)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(payload.badgeColor == .secondary ? .white.opacity(0.88) : payload.badgeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(accent.opacity(0.18))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(accent.opacity(0.36), lineWidth: 0.75)
                        )
                )
        }
    }

    private func triggerPulse() {
        guard !reduceMotion, payload.artwork == nil else { return }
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
        return Color(hue: Double(h), saturation: Double(max(0.60, s)), brightness: Double(max(0.85, b)))
    }

    private func batteryColor(_ percent: Int) -> Color {
        if percent > 50 { return Color(red: 0.22, green: 0.86, blue: 0.48) }
        if percent > 20 { return Color(red: 1.0, green: 0.74, blue: 0.18) }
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
