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
    let eyebrowOverride: String?
    let isPlaying: Bool?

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
        progress: Double? = nil,
        eyebrowOverride: String? = nil,
        isPlaying: Bool? = nil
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
        self.eyebrowOverride = eyebrowOverride
        self.isPlaying = isPlaying
    }

    var preferredCardHeight: CGFloat {
        if artwork != nil { return 60 }
        if progress != nil { return 44 }
        if batteryPercent != nil || subtitle != nil { return 56 }
        return 52
    }

    var preferredCardWidth: CGFloat {
        if artwork != nil { return 300 }
        if progress != nil { return 264 }
        if batteryPercent != nil { return 288 }
        if subtitle != nil { return 286 }
        return 278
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
            && lhs.eyebrowOverride == rhs.eyebrowOverride
            && lhs.isPlaying == rhs.isPlaying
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
        let topPadding: CGFloat = 14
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
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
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
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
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
            progress: existing.progress,
            eyebrowOverride: existing.eyebrowOverride,
            isPlaying: existing.isPlaying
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
            try? await Task.sleep(for: .milliseconds(240))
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
                    x: state.isPresented || reduceMotion ? 1.0 : 0.86,
                    y: state.isPresented || reduceMotion ? 1.0 : 0.74,
                    anchor: .top
                )
                .offset(y: state.isPresented || reduceMotion ? 0 : -10)
                .opacity(state.isPresented ? 1.0 : 0.0)
            }
            Color.clear.frame(height: state.bottomPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }
}

private struct TitaniumTheme {
    let tint: Color
    let tintStrength: Double
    let eyebrow: String
}

struct NotificationDropdownCardView: View {
    let payload: NotificationDropdownPayload
    let pulseToken: Int
    let onTap: () -> Void

    @State private var isHovered = false
    @State private var ringExpanded = false
    @State private var eqExpanded = false
    @State private var arcProgress: Double = 0
    @State private var pulseTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cornerRadius: CGFloat {
        if payload.progress != nil { return 22 }
        if payload.artwork != nil || payload.batteryPercent != nil || payload.subtitle != nil { return 24 }
        return 22
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let theme = resolvedTheme(for: payload)

        Button(action: onTap) {
            Group {
                if let progress = payload.progress {
                    levelHUDContent(progress: progress, theme: theme)
                } else {
                    standardContent(theme: theme)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ObsidianTitaniumSurface(
                    tint: theme.tint,
                    tintStrength: theme.tintStrength,
                    cornerRadius: cornerRadius,
                    lineWidth: 0.65,
                    isHovered: isHovered
                )
            }
            .clipShape(shape)
            .contentShape(shape)
            .scaleEffect(isHovered && !reduceMotion ? 1.012 : 1.0, anchor: .top)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: isHovered)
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

    // MARK: - Pro Audio Slider Pill (Volume / Brightness)

    private func levelHUDContent(progress: Double, theme: TitaniumTheme) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let isMuted = clamped <= 0.001 && payload.iconName.hasPrefix("speaker.")
        let isNeutral = !isMuted && payload.iconName != "sun.max.fill"
        let readout = payload.badgeText ?? "\(Int((clamped * 100).rounded()))%"
        let iconColor = isMuted ? PremiumPalette.rose.opacity(0.92) : (isNeutral ? PremiumPalette.pearl : theme.tint)

        return HStack(spacing: 11) {
            Image(systemName: payload.iconName)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(theme.eyebrow)
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .tracking(0.65)
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(readout)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isMuted ? PremiumPalette.rose.opacity(0.92) : PremiumPalette.inkPrimary)
                        .lineLimit(1)
                }

                GeometryReader { geo in
                    let trackWidth = geo.size.width
                    let fillWidth: CGFloat = clamped == 0 ? 0 : max(4, trackWidth * clamped)
                    let tipCenterX = min(trackWidth - 2.5, max(2.5, fillWidth - 2.5))

                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.12))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.45)
                            )

                        if clamped > 0 {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: isNeutral
                                            ? [Color.white.opacity(0.72), PremiumPalette.pearl]
                                            : [theme.tint.opacity(0.84), PremiumPalette.pearl],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: fillWidth)

                            Circle()
                                .fill(isNeutral ? PremiumPalette.pearl : theme.tint)
                                .frame(width: 5, height: 5)
                                .overlay(
                                    Circle()
                                        .strokeBorder(PremiumPalette.obsidianBottom.opacity(0.55), lineWidth: 0.5)
                                )
                                .position(x: tipCenterX, y: geo.size.height / 2)
                        }
                    }
                }
                .frame(height: 4)
                .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: clamped)
            }
        }
        .padding(.horizontal, 15)
    }

    // MARK: - Quiet Luxury Music / Bluetooth / Battery / Notices

    private func standardContent(theme: TitaniumTheme) -> some View {
        let isBluetoothConnected = payload.subtitle?.hasPrefix("Connected") == true

        return HStack(spacing: 11) {
            leadingVisual(theme: theme)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(theme.eyebrow)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .tracking(0.70)
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)

                Text(payload.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .tracking(-0.15)
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle = payload.subtitle, !subtitle.isEmpty {
                    HStack(spacing: 5) {
                        if isBluetoothConnected {
                            Circle()
                                .fill(PremiumPalette.sage)
                                .frame(width: 5, height: 5)
                        }
                        Text(subtitle)
                            .font(.system(size: 10.8, weight: .regular, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingAccessory(theme: theme)
        }
        .padding(.leading, payload.artwork != nil ? 10 : 11)
        .padding(.trailing, payload.artwork != nil ? 16 : 13)
    }

    @ViewBuilder
    private func leadingVisual(theme: TitaniumTheme) -> some View {
        if let artwork = payload.artwork {
            Image(nsImage: artwork)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                )
        } else {
            let size: CGFloat = (payload.batteryPercent != nil || payload.subtitle != nil) ? 36 : 32
            ZStack {
                if !reduceMotion {
                    Circle()
                        .stroke(theme.tint.opacity(ringExpanded ? 0.0 : 0.36), lineWidth: 0.75)
                        .frame(width: size, height: size)
                        .scaleEffect(ringExpanded ? 1.42 : 0.90)
                        .animation(.easeOut(duration: 0.62), value: ringExpanded)
                }

                Circle()
                    .fill(PremiumPalette.cardRecessed)
                    .overlay(Circle().fill(theme.tint.opacity(0.14)))
                    .overlay(
                        Circle()
                            .strokeBorder(theme.tint.opacity(0.28), lineWidth: 0.55)
                    )
                    .frame(width: size, height: size)

                Image(systemName: payload.iconName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(theme.tint)
            }
            .frame(width: size, height: size)
        }
    }

    @ViewBuilder
    private func trailingAccessory(theme: TitaniumTheme) -> some View {
        if let battery = payload.batteryPercent {
            batteryGaugeRing(percent: battery)
        } else if payload.isPlaying == false {
            ZStack {
                Circle()
                    .fill(PremiumPalette.cardRecessed)
                Circle()
                    .strokeBorder(theme.tint.opacity(0.32), lineWidth: 0.55)
                Image(systemName: "pause.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.86))
            }
            .frame(width: 24, height: 24)
            .accessibilityLabel("Paused")
        } else if payload.artwork != nil {
            equalizerBars(theme: theme)
        } else if let badge = payload.badgeText, !badge.isEmpty {
            Text(badge.uppercased())
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .tracking(0.45)
                .monospacedDigit()
                .foregroundStyle(theme.tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(PremiumPalette.cardRecessed)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(theme.tint.opacity(0.32), lineWidth: 0.55)
                        )
                )
        } else {
            ZStack {
                Circle()
                    .fill(PremiumPalette.cardRecessed)
                Circle()
                    .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5)
                Image(systemName: trailingGlyphName(for: payload))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .frame(width: 20, height: 20)
        }
    }

    private func batteryGaugeRing(percent: Int) -> some View {
        let clampedPercent = min(100, max(0, percent))
        let tint = batteryTint(clampedPercent)
        let shownFraction = CGFloat(min(1.0, max(0.0, arcProgress)))

        return ZStack {
            Circle()
                .fill(tint.opacity(0.06))
                .frame(width: 30, height: 30)

            Circle()
                .stroke(tint.opacity(0.18), lineWidth: 2.3)
                .frame(width: 27, height: 27)

            Circle()
                .trim(from: 0, to: shownFraction)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 27, height: 27)

            Text("\(clampedPercent)")
                .font(.system(size: clampedPercent == 100 ? 8.5 : 9.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PremiumPalette.inkPrimary)
        }
        .frame(width: 30, height: 30)
    }

    private func equalizerBars(theme: TitaniumTheme) -> some View {
        let restHeights: [CGFloat] = [7.5, 13.5, 9.5]
        let initialHeights: [CGFloat] = [5.5, 10.0, 7.0]
        let colors: [Color] = [
            theme.tint.opacity(0.76),
            PremiumPalette.pearl.opacity(0.95),
            theme.tint.opacity(0.68)
        ]

        return HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                let targetHeight = (eqExpanded || reduceMotion) ? restHeights[index] : initialHeights[index]
                Capsule(style: .continuous)
                    .fill(colors[index])
                    .frame(width: 2.2, height: targetHeight)
                    .animation(
                        reduceMotion
                            ? nil
                            : .spring(response: 0.36, dampingFraction: 0.72).delay(Double(index) * 0.04),
                        value: eqExpanded
                    )
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    // MARK: - One-Shot Entrance Motion (0% Idle CPU)

    private func triggerEntranceFX() {
        pulseTask?.cancel()
        pulseTask = nil

        if reduceMotion {
            ringExpanded = true
            eqExpanded = true
            syncArcProgress(payload.batteryPercent)
            return
        }

        ringExpanded = false
        eqExpanded = false
        arcProgress = 0

        pulseTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }

            ringExpanded = true
            eqExpanded = true

            if let battery = payload.batteryPercent {
                withAnimation(.spring(response: 0.48, dampingFraction: 0.80).delay(0.04)) {
                    arcProgress = Double(min(100, max(0, battery))) / 100.0
                }
            }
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
            withAnimation(.spring(response: 0.40, dampingFraction: 0.82)) {
                arcProgress = target
            }
        }
    }

    // MARK: - Calm Semantic Palette Classification

    private func resolvedTheme(for payload: NotificationDropdownPayload) -> TitaniumTheme {
        let icon = payload.iconName
        let titleLower = payload.title.lowercased()

        // 1. Volume / Brightness HUD
        if let progress = payload.progress {
            if progress <= 0.001 && icon.hasPrefix("speaker.") {
                return TitaniumTheme(tint: PremiumPalette.rose, tintStrength: 0.15, eyebrow: "AUDIO")
            }
            if icon == "sun.max.fill" {
                return TitaniumTheme(tint: PremiumPalette.amber, tintStrength: 0.14, eyebrow: "DISPLAY")
            }
            return TitaniumTheme(tint: PremiumPalette.pearl, tintStrength: 0.14, eyebrow: "AUDIO")
        }

        // 2. Music track-change or Play/Pause transition
        if payload.artwork != nil || payload.isPlaying != nil || icon == "music.note" || icon == "play.fill" || icon == "pause.fill" {
            let accent = PremiumPalette.calmAccent(from: payload.iconColor, fallback: PremiumPalette.pearl)
            let eyebrow: String = {
                if let eyebrowOverride = payload.eyebrowOverride, !eyebrowOverride.isEmpty {
                    return eyebrowOverride
                }
                if let playing = payload.isPlaying {
                    return playing ? "PLAYING" : "PAUSED"
                }
                return "NOW PLAYING"
            }()
            return TitaniumTheme(tint: accent, tintStrength: payload.isPlaying == false ? 0.13 : 0.16, eyebrow: eyebrow)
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
            return TitaniumTheme(tint: PremiumPalette.slateBlue, tintStrength: 0.16, eyebrow: "BLUETOOTH")
        }

        // 4. Low battery MUST be classified before generic `bolt.fill` charging.
        if titleLower.contains("low battery")
            || titleLower.contains("low power")
            || (icon == "bolt.fill" && payload.iconColor == .red)
        {
            return TitaniumTheme(tint: PremiumPalette.rose, tintStrength: 0.17, eyebrow: "LOW BATTERY")
        }

        if icon == "bolt.fill" || titleLower.contains("charging") {
            return TitaniumTheme(tint: PremiumPalette.sage, tintStrength: 0.16, eyebrow: "CHARGING")
        }

        if let battery = payload.batteryPercent {
            if battery <= 20 {
                return TitaniumTheme(tint: PremiumPalette.rose, tintStrength: 0.17, eyebrow: "LOW BATTERY")
            }
            if battery > 50 {
                return TitaniumTheme(tint: PremiumPalette.sage, tintStrength: 0.15, eyebrow: "POWER")
            }
            return TitaniumTheme(tint: PremiumPalette.amber, tintStrength: 0.16, eyebrow: "POWER")
        }

        if icon.hasPrefix("battery.") || titleLower.contains("battery") {
            return TitaniumTheme(tint: PremiumPalette.amber, tintStrength: 0.15, eyebrow: "POWER")
        }

        // 5. File Transfer / AirDrop
        if icon == "tray.and.arrow.down" {
            if titleLower.contains("failed") {
                return TitaniumTheme(tint: PremiumPalette.rose, tintStrength: 0.16, eyebrow: "FAILED")
            }
            if titleLower.contains("complete") {
                return TitaniumTheme(tint: PremiumPalette.sage, tintStrength: 0.16, eyebrow: "RECEIVED")
            }
            return TitaniumTheme(tint: PremiumPalette.slateBlue, tintStrength: 0.15, eyebrow: "AIRDROP")
        }

        // 6. Timer / Clock
        if icon == "timer" || icon.hasPrefix("clock") {
            return TitaniumTheme(tint: PremiumPalette.amber, tintStrength: 0.15, eyebrow: "TIMER")
        }

        // 7. Generic calm fallback
        let fallbackAccent = PremiumPalette.calmAccent(from: payload.iconColor, fallback: PremiumPalette.pearl)
        return TitaniumTheme(tint: fallbackAccent, tintStrength: 0.14, eyebrow: "ALERT")
    }

    private func trailingGlyphName(for payload: NotificationDropdownPayload) -> String {
        let lower = payload.title.lowercased()
        if payload.iconName == "tray.and.arrow.down" {
            if lower.contains("complete") { return "checkmark" }
            if lower.contains("failed") { return "exclamationmark" }
            return "arrow.down"
        }
        if payload.iconName == "timer" { return "bell" }
        return "chevron.right"
    }

    private func batteryTint(_ percent: Int) -> Color {
        if percent > 50 { return PremiumPalette.sage }
        if percent > 20 { return PremiumPalette.amber }
        return PremiumPalette.rose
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
