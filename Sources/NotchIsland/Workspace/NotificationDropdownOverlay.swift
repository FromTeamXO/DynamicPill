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
        if artwork != nil { return 68 }
        if progress != nil { return 50 }
        if batteryPercent != nil || subtitle != nil { return 66 }
        return 58
    }

    var preferredCardWidth: CGFloat {
        if artwork != nil { return 320 }
        if progress != nil { return 288 }
        if batteryPercent != nil { return 308 }
        if subtitle != nil { return 296 }
        return 292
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
    @Published var bottomPadding: CGFloat = 10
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
        let topPadding: CGFloat = 22
        let bottomPadding: CGFloat = 10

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
        let isDifferentPayload = currentPayloadID != payload.id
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
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.66)) {
                        self.state.isPresented = true
                    }
                    self.presentTask = nil
                }
            }
        } else {
            if isDifferentPayload && payload.progress == nil {
                state.pulseToken &+= 1
            }
            if !state.isPresented {
                if reduced {
                    state.isPresented = true
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                        state.isPresented = true
                    }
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
                    x: state.isPresented || reduceMotion ? 1.0 : 0.56,
                    y: state.isPresented || reduceMotion ? 1.0 : 0.38,
                    anchor: .top
                )
                .offset(y: state.isPresented || reduceMotion ? 0 : -18)
                .opacity(state.isPresented ? 1.0 : 0.0)
            }
            Color.clear.frame(height: state.bottomPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }
}

private struct PrismTheme {
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let eyebrow: String
}

struct NotificationDropdownCardView: View {
    let payload: NotificationDropdownPayload
    let pulseToken: Int
    let onTap: () -> Void

    @State private var isHovered = false
    @State private var innerRingExpanded = false
    @State private var outerRingExpanded = false
    @State private var rimSwept = false
    @State private var eqExpanded = false
    @State private var arcProgress: Double = 0
    @State private var pulseTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let indigoTop = Color(red: 0.051, green: 0.055, blue: 0.133)    // #0D0E22
    private static let violetBase = Color(red: 0.071, green: 0.039, blue: 0.133)   // #120A22
    private static let electricLime = Color(red: 0.720, green: 1.0, blue: 0.220)   // #B8FF38
    private static let neonOrange = Color(red: 1.0, green: 0.455, blue: 0.145)     // #FF7425

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let theme = resolvedTheme(for: payload)

        Button(action: onTap) {
            ZStack {
                Group {
                    if let progress = payload.progress {
                        levelHUDContent(progress: progress, theme: theme)
                    } else {
                        standardPrismContent(theme: theme)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    cardBackdrop(shape: shape, theme: theme)
                }
                .overlay {
                    prismRimOverlay(shape: shape, theme: theme)
                        .allowsHitTesting(false)
                }
                .clipShape(shape)
                .contentShape(shape)

                notchBridgeGlint(theme: theme)
                    .allowsHitTesting(false)
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.022 : 1.0, anchor: .top)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .onChange(of: pulseToken) { _, _ in
            triggerEntranceFX()
        }
        .onChange(of: payload.batteryPercent) { _, newValue in
            syncArcProgress(newValue)
        }
        .onAppear {
            triggerEntranceFX()
        }
        .onDisappear {
            pulseTask?.cancel()
            pulseTask = nil
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Click to open Dynamic Pill")
    }

    // MARK: - Backdrop, Prism Rim & Notch Bridge Glint

    private func cardBackdrop(shape: RoundedRectangle, theme: PrismTheme) -> some View {
        ZStack {
            // Deep indigo-obsidian glass base (never flat black or dull grey).
            shape.fill(
                LinearGradient(
                    colors: [Self.indigoTop, CyberPalette.obsidian, Self.violetBase],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            // Primary diagonal aurora bloom anchored behind the leading emblem/artwork.
            shape.fill(
                RadialGradient(
                    colors: [
                        theme.primary.opacity(isHovered ? 0.48 : 0.38),
                        theme.primary.opacity(0.14),
                        .clear
                    ],
                    center: UnitPoint(x: 0.11, y: 0.22),
                    startRadius: 2,
                    endRadius: 155
                )
            )

            // Complementary diagonal neon bloom balancing the trailing edge.
            shape.fill(
                RadialGradient(
                    colors: [
                        theme.secondary.opacity(isHovered ? 0.38 : 0.30),
                        theme.tertiary.opacity(0.08),
                        .clear
                    ],
                    center: UnitPoint(x: 0.90, y: 0.86),
                    startRadius: 2,
                    endRadius: 145
                )
            )

            // Top-center notch-beam light spill pouring down into the glass card.
            shape.fill(
                RadialGradient(
                    colors: [
                        Color.white.opacity(isHovered ? 0.22 : 0.16),
                        theme.primary.opacity(isHovered ? 0.30 : 0.22),
                        .clear
                    ],
                    center: UnitPoint(x: 0.50, y: 0.0),
                    startRadius: 1,
                    endRadius: 72
                )
            )

            // Sleek diagonal sapphire prism sheen streak.
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: Color.white.opacity(0.065), location: 0.34),
                        .init(color: theme.primary.opacity(0.06), location: 0.48),
                        .init(color: .clear, location: 0.68)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )

            // Delicate top specular wash + grounded lower depth gradient.
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.11), location: 0.0),
                        .init(color: .clear, location: 0.34),
                        .init(color: Color.black.opacity(0.18), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private func prismRimOverlay(shape: RoundedRectangle, theme: PrismTheme) -> some View {
        let rimWidth: CGFloat = isHovered ? 1.45 : 1.2
        let spinAngle: Double = reduceMotion ? -28 : (rimSwept ? -28 : -170)

        return ZStack {
            // One-shot sweeping iridescent neon-glass rim border (zero blur, zero looping CPU).
            Color.clear
                .overlay {
                    AngularGradient(
                        gradient: Gradient(colors: [
                            theme.primary.opacity(isHovered ? 1.0 : 0.88),
                            Color.white.opacity(0.92),
                            theme.secondary.opacity(isHovered ? 0.98 : 0.84),
                            theme.tertiary.opacity(isHovered ? 0.86 : 0.66),
                            theme.primary.opacity(isHovered ? 1.0 : 0.88)
                        ]),
                        center: .center
                    )
                    .frame(width: 390, height: 390)
                    .rotationEffect(.degrees(spinAngle))
                }
                .mask {
                    shape.strokeBorder(Color.white, lineWidth: rimWidth)
                }

            // Ultra-fine top crystal specular highlight edge.
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: Color.white.opacity(0.84), location: 0.30),
                        .init(color: theme.primary.opacity(0.75), location: 0.50),
                        .init(color: Color.white.opacity(0.84), location: 0.70),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                lineWidth: 0.55
            )
            .mask(alignment: .top) {
                Rectangle().frame(height: 16)
            }

            // Subtle inner chamfer line for thick optical-glass dimension.
            RoundedRectangle(cornerRadius: 21.8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.065), lineWidth: 0.5)
                .padding(2.2)
        }
    }

    private func notchBridgeGlint(theme: PrismTheme) -> some View {
        let barWidth: CGFloat = isHovered ? 56 : 42

        return VStack(spacing: 0) {
            ZStack {
                // Soft vertical beam aura linking the pill up toward the camera island.
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.clear, theme.secondary.opacity(0.58), theme.primary.opacity(0.95)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 2.2, height: 9)
                    .offset(y: -4.5)

                // Soft non-blurred elliptical crown glow right on the top crystal edge.
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.46),
                                theme.primary.opacity(0.40),
                                .clear
                            ],
                            center: .center,
                            startRadius: 1,
                            endRadius: 20
                        )
                    )
                    .frame(width: 42, height: 42)
                    .scaleEffect(x: isHovered ? 1.55 : 1.25, y: 0.34)
                    .offset(y: 0.4)

                // Crisp neon-white notch-bridge glint bar resting flush on the top rim.
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                .clear,
                                theme.primary.opacity(0.96),
                                Color.white,
                                theme.secondary.opacity(0.96),
                                .clear
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: barWidth, height: 2.6)
                    .offset(y: 0.4)
            }
            .frame(height: 0)
            Spacer(minLength: 0)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72), value: isHovered)
    }

    // MARK: - Futuristic Single-Row Aurora Meter HUD (Volume / Brightness)

    private func levelHUDContent(progress: Double, theme: PrismTheme) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let isMuted = clamped <= 0.001 && payload.iconName.hasPrefix("speaker.")
        let readout = payload.badgeText ?? "\(Int((clamped * 100).rounded()))%"

        return HStack(spacing: 12) {
            // Glowing neon orb icon.
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.primary.opacity(0.52), .clear],
                            center: .center,
                            startRadius: 2,
                            endRadius: 22
                        )
                    )
                    .frame(width: 44, height: 44)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [theme.primary, theme.secondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 30, height: 30)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.80), theme.primary.opacity(0.35)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.85
                            )
                    }

                Image(systemName: payload.iconName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    eyebrowBadge(text: theme.eyebrow, theme: theme)
                    Spacer(minLength: 4)
                    Text(readout)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.white, isMuted ? theme.primary.opacity(0.85) : theme.secondary.opacity(0.95)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }

                GeometryReader { geo in
                    let trackWidth = geo.size.width
                    let fillWidth: CGFloat = clamped == 0 ? 0 : max(8, trackWidth * clamped)
                    let beadCenterX = min(trackWidth - 3.5, max(3.5, fillWidth - 3.5))

                    ZStack(alignment: .leading) {
                        // Recessed dark track with fine rim.
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.11))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.55)
                            )

                        // Subtle instrument tick notches.
                        HStack(spacing: 0) {
                            Spacer()
                            Rectangle().fill(Color.white.opacity(0.18)).frame(width: 0.7, height: 3.8)
                            Spacer()
                            Rectangle().fill(Color.white.opacity(0.22)).frame(width: 0.7, height: 4.6)
                            Spacer()
                            Rectangle().fill(Color.white.opacity(0.18)).frame(width: 0.7, height: 3.8)
                            Spacer()
                        }

                        // Thick glossy aurora fill bar.
                        if clamped > 0 {
                            ZStack(alignment: .top) {
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [theme.primary, theme.secondary, Color.white.opacity(0.96)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )

                                // Upper specular gloss highlight.
                                Capsule(style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.55), .clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(height: 3.2)
                                    .padding(.horizontal, 2)
                                    .padding(.top, 0.8)
                            }
                            .frame(width: fillWidth)

                            // Bright luminous tip bead right at the fill head.
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [
                                                Color.white.opacity(0.85),
                                                theme.primary.opacity(0.65),
                                                .clear
                                            ],
                                            center: .center,
                                            startRadius: 1,
                                            endRadius: 9
                                        )
                                    )
                                    .frame(width: 18, height: 18)

                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 7, height: 7)
                                    .overlay(
                                        Circle().strokeBorder(theme.primary.opacity(0.75), lineWidth: 0.9)
                                    )
                            }
                            .position(x: beadCenterX, y: geo.size.height / 2)
                        }
                    }
                }
                .frame(height: 8.5)
                .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84), value: clamped)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
    }

    // MARK: - Vibrant Standard / Music / Bluetooth / Battery Content

    private func standardPrismContent(theme: PrismTheme) -> some View {
        let isBluetoothConnected = payload.subtitle?.hasPrefix("Connected") == true

        return HStack(spacing: 12) {
            leadingVisual(theme: theme)

            VStack(alignment: .leading, spacing: 2.5) {
                eyebrowBadge(text: theme.eyebrow, theme: theme)

                Text(payload.title)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .tracking(-0.15)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.white, Color.white.opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle = payload.subtitle, !subtitle.isEmpty {
                    HStack(spacing: 5.5) {
                        if isBluetoothConnected {
                            ZStack {
                                Circle()
                                    .fill(CyberPalette.neonMint.opacity(0.28))
                                    .frame(width: 10, height: 10)
                                Circle()
                                    .fill(CyberPalette.neonMint)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        Text(subtitle)
                            .font(.system(size: 10.8, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.68))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingAccessory(theme: theme)
        }
        .padding(.leading, payload.artwork != nil ? 11 : 12)
        .padding(.trailing, 14)
    }

    private func eyebrowBadge(text: String, theme: PrismTheme) -> some View {
        HStack(spacing: 4.5) {
            Circle()
                .fill(theme.primary)
                .frame(width: 4.5, height: 4.5)
            Text(text)
                .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                .tracking(1.15)
                .foregroundStyle(
                    LinearGradient(
                        colors: [theme.primary, theme.secondary.opacity(0.95)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func leadingVisual(theme: PrismTheme) -> some View {
        if let artwork = payload.artwork {
            ZStack {
                // Soft dual-tone neon radial halo behind album artwork (zero blur).
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [theme.primary.opacity(0.58), theme.secondary.opacity(0.24), .clear],
                            center: .center,
                            startRadius: 14,
                            endRadius: 34
                        )
                    )
                    .frame(width: 64, height: 64)

                // Outer dual-tone glowing neon frame ring.
                RoundedRectangle(cornerRadius: 15.5, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [theme.primary, Color.white.opacity(0.88), theme.secondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.6
                    )
                    .frame(width: 49, height: 49)

                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 43, height: 43)
                    .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.55)
                    )
            }
            .frame(width: 49, height: 49)
        } else {
            let size: CGFloat = (payload.batteryPercent != nil || payload.subtitle != nil) ? 40 : 36
            ZStack {
                // One-shot dual concentric sonar pulse rings.
                if !reduceMotion {
                    Circle()
                        .stroke(theme.primary.opacity(innerRingExpanded ? 0.0 : 0.65), lineWidth: 1.35)
                        .frame(width: size, height: size)
                        .scaleEffect(innerRingExpanded ? 1.56 : 0.88)
                        .animation(.easeOut(duration: 0.68), value: innerRingExpanded)

                    Circle()
                        .stroke(theme.secondary.opacity(outerRingExpanded ? 0.0 : 0.52), lineWidth: 1.0)
                        .frame(width: size, height: size)
                        .scaleEffect(outerRingExpanded ? 1.88 : 0.86)
                        .animation(.easeOut(duration: 0.88), value: outerRingExpanded)
                }

                // Soft aurora halo behind orb (zero blur).
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [theme.primary.opacity(0.55), theme.secondary.opacity(0.20), .clear],
                            center: .center,
                            startRadius: 6,
                            endRadius: size * 0.85
                        )
                    )
                    .frame(width: size * 1.65, height: size * 1.65)

                // Layered neon glass orb emblem.
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [theme.primary, theme.secondary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)
                    .overlay {
                        // Top-left crystal specular reflection inside the orb.
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color.white.opacity(0.45), .clear],
                                    center: UnitPoint(x: 0.28, y: 0.22),
                                    startRadius: 1,
                                    endRadius: size * 0.58
                                )
                            )
                    }
                    .overlay {
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.82), theme.primary.opacity(0.35), theme.tertiary.opacity(0.45)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                    }

                Image(systemName: payload.iconName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: size * 0.43, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func trailingAccessory(theme: PrismTheme) -> some View {
        if let battery = payload.batteryPercent {
            batteryGaugeRing(percent: battery)
        } else if payload.artwork != nil {
            auroraEqualizerGlyph(theme: theme)
        } else if let badge = payload.badgeText, !badge.isEmpty {
            Text(badge.uppercased())
                .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                .tracking(0.6)
                .monospacedDigit()
                .foregroundStyle(Color.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.primary.opacity(0.32), theme.secondary.opacity(0.24)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [theme.primary.opacity(0.80), theme.secondary.opacity(0.60)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    ),
                                    lineWidth: 0.85
                                )
                        )
                )
        } else {
            // Subtle glass spark pill giving crisp asymmetric visual closure.
            let trailingSymbol = trailingGlyphName(for: payload)
            ZStack {
                Circle()
                    .fill(theme.primary.opacity(0.14))
                Circle()
                    .strokeBorder(theme.primary.opacity(0.38), lineWidth: 0.7)
                Image(systemName: trailingSymbol)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(theme.primary)
            }
            .frame(width: 24, height: 24)
        }
    }

    private func batteryGaugeRing(percent: Int) -> some View {
        let clampedPercent = min(100, max(0, percent))
        let colors = batteryGradientColors(clampedPercent)
        let shownFraction = CGFloat(min(1.0, max(0.0, arcProgress)))
        let ringDiameter: CGFloat = 34
        let radius: CGFloat = ringDiameter / 2
        let tipAngle = -Double.pi / 2.0 + Double(shownFraction) * 2.0 * Double.pi
        let tipX = radius * cos(tipAngle)
        let tipY = radius * sin(tipAngle)

        return ZStack {
            // Soft neon aura behind gauge.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [colors.start.opacity(0.32), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: 23
                    )
                )
                .frame(width: 46, height: 46)

            // Recessed obsidian dial center.
            Circle()
                .fill(CyberPalette.obsidian.opacity(0.72))
                .frame(width: 34, height: 34)

            // Unfilled track ring.
            Circle()
                .stroke(colors.start.opacity(0.22), lineWidth: 3.1)
                .frame(width: ringDiameter, height: ringDiameter)

            // Neon gradient progress arc.
            Circle()
                .trim(from: 0, to: shownFraction)
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [colors.start, colors.end, colors.start]),
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    style: StrokeStyle(lineWidth: 3.2, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: ringDiameter, height: ringDiameter)

            // Tiny luminous arc-tip spark dot.
            if shownFraction > 0.02 {
                Circle()
                    .fill(Color.white)
                    .frame(width: 4.5, height: 4.5)
                    .overlay(Circle().strokeBorder(colors.end, lineWidth: 0.7))
                    .offset(x: tipX, y: tipY)
            }

            // Crisp bold numeric percentage inside ring.
            Text("\(clampedPercent)")
                .font(.system(size: clampedPercent == 100 ? 9.5 : 10.5, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white)
        }
        .frame(width: 38, height: 38)
    }

    private func auroraEqualizerGlyph(theme: PrismTheme) -> some View {
        let restHeights: [CGFloat] = [10, 19, 14, 8]
        let compactHeights: [CGFloat] = [7, 13, 9, 6]
        let barColors: [[Color]] = [
            [theme.primary, Color.white.opacity(0.95)],
            [theme.secondary, theme.primary],
            [theme.tertiary, Color.white.opacity(0.92)],
            [theme.primary, theme.secondary]
        ]

        return HStack(alignment: .center, spacing: 2.8) {
            ForEach(0..<4, id: \.self) { index in
                let targetHeight = (eqExpanded || reduceMotion) ? restHeights[index] : compactHeights[index]
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: barColors[index],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .frame(width: 3, height: targetHeight)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.42, dampingFraction: 0.52).delay(Double(index) * 0.045),
                        value: eqExpanded
                    )
            }
        }
        .frame(height: 20)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(theme.primary.opacity(0.14))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [theme.primary.opacity(0.55), theme.secondary.opacity(0.40)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                )
        )
        .accessibilityHidden(true)
    }

    // MARK: - One-Shot Entrance Effects (0% Idle CPU)

    private func triggerEntranceFX() {
        pulseTask?.cancel()
        pulseTask = nil

        if reduceMotion {
            rimSwept = true
            eqExpanded = true
            innerRingExpanded = true
            outerRingExpanded = true
            syncArcProgress(payload.batteryPercent)
            return
        }

        innerRingExpanded = false
        outerRingExpanded = false
        rimSwept = false
        eqExpanded = false
        arcProgress = 0

        pulseTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }

            innerRingExpanded = true
            eqExpanded = true

            withAnimation(.easeOut(duration: 1.05)) {
                rimSwept = true
            }
            if let battery = payload.batteryPercent {
                withAnimation(.spring(response: 0.58, dampingFraction: 0.76).delay(0.05)) {
                    arcProgress = Double(min(100, max(0, battery))) / 100.0
                }
            }

            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }
            outerRingExpanded = true
            pulseTask = nil
        }
    }

    private func syncArcProgress(_ percent: Int?) {
        guard let percent else {
            arcProgress = 0
            return
        }
        let target = Double(min(100, max(0, percent))) / 100.0
        if reduceMotion {
            arcProgress = target
        } else {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.80)) {
                arcProgress = target
            }
        }
    }

    // MARK: - Cyber-Glass Palette Mapping

    private func resolvedTheme(for payload: NotificationDropdownPayload) -> PrismTheme {
        let icon = payload.iconName
        let titleLower = payload.title.lowercased()

        // 1. Volume / Brightness meter pills
        if let progress = payload.progress {
            if progress <= 0.001 && icon.hasPrefix("speaker.") {
                return PrismTheme(
                    primary: CyberPalette.neonCoral,
                    secondary: CyberPalette.auroraPink,
                    tertiary: CyberPalette.auroraViolet,
                    eyebrow: "AUDIO"
                )
            }
            if icon == "sun.max.fill" {
                return PrismTheme(
                    primary: CyberPalette.neonAmber,
                    secondary: Self.electricLime,
                    tertiary: CyberPalette.neonCoral,
                    eyebrow: "DISPLAY"
                )
            }
            return PrismTheme(
                primary: CyberPalette.auroraCyan,
                secondary: CyberPalette.neonMint,
                tertiary: CyberPalette.auroraViolet,
                eyebrow: "AUDIO"
            )
        }

        // 2. Music track-change
        if payload.artwork != nil || icon == "music.note" {
            let accent = vibrantAccent(payload.iconColor, fallback: CyberPalette.auroraPink)
            let complement = shiftedComplement(from: accent, fallback: CyberPalette.auroraViolet)
            return PrismTheme(
                primary: accent,
                secondary: complement,
                tertiary: CyberPalette.auroraCyan,
                eyebrow: "NOW PLAYING"
            )
        }

        // 3. Bluetooth / Headphones
        if payload.subtitle?.hasPrefix("Connected") == true
            || payload.badgeText?.uppercased() == "BT"
            || icon.contains("airpods")
            || icon.contains("beats")
            || icon.contains("headphone")
            || icon.contains("earbud")
            || icon.contains("homepod")
            || icon.contains("hifispeaker")
        {
            return PrismTheme(
                primary: CyberPalette.auroraCyan,
                secondary: CyberPalette.auroraViolet,
                tertiary: CyberPalette.neonMint,
                eyebrow: "BLUETOOTH"
            )
        }

        // 4. Charging / Battery / Power (check low battery before generic bolt.fill!)
        if titleLower.contains("low battery")
            || titleLower.contains("low power")
            || (icon == "bolt.fill" && payload.iconColor == .red)
        {
            return PrismTheme(
                primary: CyberPalette.neonCoral,
                secondary: CyberPalette.auroraPink,
                tertiary: CyberPalette.neonAmber,
                eyebrow: "LOW BATTERY"
            )
        }
        if icon == "bolt.fill" || titleLower.contains("charging") {
            return PrismTheme(
                primary: CyberPalette.neonMint,
                secondary: CyberPalette.auroraCyan,
                tertiary: CyberPalette.neonAmber,
                eyebrow: "CHARGING"
            )
        }
        if let battery = payload.batteryPercent {
            if battery <= 20 {
                return PrismTheme(
                    primary: CyberPalette.neonCoral,
                    secondary: CyberPalette.auroraPink,
                    tertiary: CyberPalette.neonAmber,
                    eyebrow: "LOW BATTERY"
                )
            }
            if battery > 50 {
                return PrismTheme(
                    primary: CyberPalette.neonMint,
                    secondary: CyberPalette.auroraCyan,
                    tertiary: CyberPalette.auroraViolet,
                    eyebrow: "POWER"
                )
            }
            return PrismTheme(
                primary: CyberPalette.neonAmber,
                secondary: Self.neonOrange,
                tertiary: CyberPalette.auroraPink,
                eyebrow: "POWER"
            )
        }
        if icon.hasPrefix("battery.") || titleLower.contains("battery") {
            return PrismTheme(
                primary: CyberPalette.neonAmber,
                secondary: Self.neonOrange,
                tertiary: CyberPalette.auroraViolet,
                eyebrow: "POWER"
            )
        }

        // 5. File Transfer / AirDrop
        if icon == "tray.and.arrow.down" {
            if titleLower.contains("failed") {
                return PrismTheme(
                    primary: CyberPalette.neonCoral,
                    secondary: CyberPalette.auroraPink,
                    tertiary: CyberPalette.neonAmber,
                    eyebrow: "FAILED"
                )
            }
            if titleLower.contains("complete") {
                return PrismTheme(
                    primary: CyberPalette.neonMint,
                    secondary: CyberPalette.auroraCyan,
                    tertiary: CyberPalette.auroraViolet,
                    eyebrow: "RECEIVED"
                )
            }
            return PrismTheme(
                primary: CyberPalette.neonSky,
                secondary: CyberPalette.auroraViolet,
                tertiary: CyberPalette.auroraCyan,
                eyebrow: "AIRDROP"
            )
        }

        // 6. Timer / Clock
        if icon == "timer" || icon.hasPrefix("clock") {
            return PrismTheme(
                primary: CyberPalette.neonAmber,
                secondary: CyberPalette.auroraPink,
                tertiary: CyberPalette.auroraViolet,
                eyebrow: "TIMER"
            )
        }

        // 7. Generic vibrant alert fallback
        let fallbackAccent = vibrantAccent(payload.iconColor, fallback: CyberPalette.auroraCyan)
        return PrismTheme(
            primary: fallbackAccent,
            secondary: CyberPalette.auroraViolet,
            tertiary: CyberPalette.auroraPink,
            eyebrow: "ALERT"
        )
    }

    private func trailingGlyphName(for payload: NotificationDropdownPayload) -> String {
        let lower = payload.title.lowercased()
        if payload.iconName == "tray.and.arrow.down" {
            if lower.contains("complete") { return "checkmark" }
            if lower.contains("failed") { return "exclamationmark" }
            return "arrow.down"
        }
        if payload.iconName == "timer" { return "bell.fill" }
        return "chevron.right"
    }

    private func vibrantAccent(_ raw: Color, fallback: Color) -> Color {
        guard let rgb = NSColor(raw).usingColorSpace(.sRGB) else { return fallback }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.10 || b < 0.15 { return fallback }
        return Color(hue: Double(h), saturation: Double(max(0.76, s)), brightness: Double(max(0.95, b)))
    }

    private func shiftedComplement(from accent: Color, fallback: Color) -> Color {
        guard let rgb = NSColor(accent).usingColorSpace(.sRGB) else { return fallback }
        var h: CGFloat = 0
        var s: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        rgb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.10 { return fallback }
        let shiftedHue = (Double(h) + 0.16).truncatingRemainder(dividingBy: 1.0)
        return Color(hue: shiftedHue, saturation: Double(max(0.78, s)), brightness: 0.98)
    }

    private func batteryGradientColors(_ percent: Int) -> (start: Color, end: Color) {
        if percent > 50 {
            return (CyberPalette.neonMint, CyberPalette.auroraCyan)
        }
        if percent > 20 {
            return (CyberPalette.neonAmber, Self.neonOrange)
        }
        return (CyberPalette.neonCoral, CyberPalette.auroraPink)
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
