import AppKit
import SwiftUI

struct SettingsWelcomePane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var media: MediaRemoteController
    let onSelectPane: (SettingsWindow.Pane) -> Void
    let onGetStarted: () -> Void

    @AppStorage("allowMusicAutomation") private var allowMusic = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var tiltX: Double = 0
    @State private var tiltY: Double = 0
    @State private var isHeroHovering = false
    @State private var setupCompleted = UserDefaults.standard.bool(forKey: "welcomeCompleted")

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
    }

    private var detectedSummary: String {
        let displays = DisplayResolver.connectedDisplays()
        guard let display = DisplayResolver.resolve(
            displays: displays,
            selection: workspace.displaySelection,
            preferredID: workspace.preferredDisplayID
        ).first ?? displays.first else {
            return HardwareModelDetector.modelIdentifier()
        }
        return DeviceDisplayProfile.resolveMetrics(
            for: display,
            mode: workspace.deviceProfilePreset,
            override: workspace.override(for: display.id),
            defaultWingPadding: workspace.notchWingPadding,
            defaultMaxWidth: workspace.notchMaxWidth,
            defaultCapsuleHeight: workspace.capsuleHeight,
            defaultCornerRadius: workspace.capsuleCornerRadius,
            defaultFloatingTopInset: workspace.floatingTopInset
        ).summary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            heroStage

            bentoFeatureGrid

            // Interactive Mode Toggle Cards
            VStack(alignment: .leading, spacing: 9) {
                Text("Choose Where Dynamic Pill Lives")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.76))

                HStack(spacing: 12) {
                    modeCard(
                        mode: .notch,
                        symbol: "rectangle.topthird.inset.filled",
                        subtitle: "Lives flush in the Mac notch (or floats top-center on flat displays)."
                    )
                    modeCard(
                        mode: .menuBar,
                        symbol: "menubar.rectangle",
                        subtitle: "Compact live pill tucked cleanly into your macOS menu bar."
                    )
                }
            }

            // Quick Permissions Checklist
            SettingsCard("Quick Permissions Checklist", icon: "checkmark.shield.fill") {
                setupRow(
                    symbol: "music.note",
                    tint: .pink,
                    title: "Apple Music",
                    detail: allowMusic && media.musicAccessDenied
                        ? "Allow Music in Privacy & Security → Automation."
                        : "Artwork, Favorite ❤️, synced lyrics, and playback controls."
                ) {
                    if allowMusic && media.musicAccessDenied {
                        Button("Settings") { media.openAutomationSettings() }
                            .controlSize(.small)
                    }
                    Toggle("Apple Music", isOn: $allowMusic)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: allowMusic) { _, enabled in
                            media.automationChanged(enabled: enabled)
                        }
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "play.circle.fill",
                    tint: .green,
                    title: "Spotify",
                    detail: "Automation access for live artwork, local Favorites, and skip controls."
                ) {
                    Button("Connect") {
                        model.media.connect(PlaybackDeck.spotify)
                    }
                    .controlSize(.small)
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "safari",
                    tint: .blue,
                    title: "Safari & Web Video Speed",
                    detail: safariStatusText
                ) {
                    if media.safariStatus == -1743 {
                        Button("Settings") { media.openAutomationSettings() }
                            .controlSize(.small)
                    }
                    Button(media.requestingSafari ? "Waiting…" : (media.safariStatus == nil ? "Request" : "Check")) {
                        media.requestSafariAccess()
                    }
                    .controlSize(.small)
                    .disabled(media.requestingSafari)
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "tray.and.arrow.down.fill",
                    tint: .cyan,
                    title: "Downloads & Incoming AirDrops",
                    detail: receipts.unavailable
                        ? "Allow Downloads access in Privacy & Security → Files & Folders."
                        : "Detects AirDrops and finished downloads in ~/Downloads."
                ) {
                    if receipts.unavailable {
                        Button("Allow…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                    Toggle("Incoming AirDrops", isOn: Binding(
                        get: { receipts.enabled },
                        set: { receipts.setEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }

            // Bottom action bar
            HStack {
                Text("Closing this window keeps Dynamic Pill running in your notch. Use Power in the notch header to quit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Button {
                    UserDefaults.standard.set(true, forKey: "welcomeCompleted")
                    setupCompleted = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: setupCompleted ? "checkmark.circle.fill" : "checkmark.circle")
                        Text(setupCompleted ? "Setup Complete" : "Mark Setup Complete")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .foregroundStyle(setupCompleted ? .black : .white)
                    .background(
                        setupCompleted
                            ? AnyShapeStyle(Color.mint.gradient)
                            : AnyShapeStyle(Color.white.opacity(0.12)),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.78)) {
                appeared = true
            }
        }
    }

    // MARK: - 3D Mouse-Reactive Hero Stage

    private var heroStage: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            let cyan = Color(red: 0.0, green: 0.94, blue: 1.0)
            let violet = Color(red: 0.545, green: 0.361, blue: 0.965)
            let magenta = Color(red: 1.0, green: 0.180, blue: 0.576)

            VStack(spacing: 14) {
                // Floating micro-badges
                HStack(spacing: 8) {
                    heroMicroBadge("ZERO PURPLE DOT", tint: .mint)
                    heroMicroBadge("0% IDLE CPU", tint: cyan)
                    heroMicroBadge("APPLE SILICON", tint: violet)
                }
                .padding(.top, 2)

                // Floating 3D Dynamic Pill preview
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(LinearGradient(colors: [cyan, violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 22, height: 22)
                            .overlay(
                                Image(systemName: "waveform")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(.white)
                            )
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 1, height: 14)
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(magenta)
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(cyan)
                        Image(systemName: "airpodspro")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.mint)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white.opacity(0.18))
                            .frame(width: 1, height: 14)
                        Image(systemName: "eyedropper")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(violet)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .background(
                        Color.black.opacity(0.88),
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 8,
                            bottomLeadingRadius: 20,
                            bottomTrailingRadius: 20,
                            topTrailingRadius: 8,
                            style: .continuous
                        )
                    )
                    .overlay(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 8,
                            bottomLeadingRadius: 20,
                            bottomTrailingRadius: 20,
                            topTrailingRadius: 8,
                            style: .continuous
                        )
                        .strokeBorder(
                            LinearGradient(
                                colors: [cyan.opacity(0.75), violet.opacity(0.65), magenta.opacity(0.55)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: 1.2
                        )
                    )

                    // Mini silk wave ribbon beneath the 3D pill
                    Canvas { context, size in
                        var path = Path()
                        let steps = 40
                        let midY = size.height * 0.32
                        for i in 0...steps {
                            let u = CGFloat(i) / CGFloat(steps)
                            let x = u * size.width
                            let env = pow(sin(Double(u) * .pi), 1.5)
                            let y = midY + CGFloat(sin(Double(u) * 10.0 + t * 4.2) * env * 6.5)
                            if i == 0 {
                                path.move(to: CGPoint(x: x, y: y))
                            } else {
                                path.addLine(to: CGPoint(x: x, y: y))
                            }
                        }
                        let grad = Gradient(colors: [cyan.opacity(0.0), cyan, violet, magenta, magenta.opacity(0.0)])
                        let shading = GraphicsContext.Shading.linearGradient(
                            grad,
                            startPoint: .zero,
                            endPoint: CGPoint(x: size.width, y: 0)
                        )
                        context.stroke(path, with: shading, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                        context.stroke(path, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    }
                    .frame(width: 210, height: 18)
                }
                .scaleEffect(appeared || reduceMotion ? (isHeroHovering ? 1.04 : 1.0) : 0.88)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : tiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .padding(.vertical, 6)

                // Headline + subtitle + detected model pill
                VStack(spacing: 7) {
                    Text("Your Mac's Notch, Evolved.")
                        .font(.system(size: 27, weight: .heavy, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [.white, cyan.opacity(0.92), Color(red: 0.84, green: 0.72, blue: 1.0)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )

                    Text("Liquid-glass controls, universal video themes, OCR clipboard, AirPods popups & fast app launching — zero bloat.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)

                    HStack(spacing: 6) {
                        Circle().fill(.mint).frame(width: 6, height: 6)
                        Text("v\(appVersion) · \(HardwareModelDetector.modelIdentifier()) · \(detectedSummary)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.06), in: Capsule())
                }

                // Dual glowing CTA pills
                HStack(spacing: 12) {
                    Button(action: onGetStarted) {
                        HStack(spacing: 6) {
                            Text("Customize Notch →")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .foregroundStyle(.black)
                        .background(
                            LinearGradient(colors: [cyan, .mint], startPoint: .leading, endPoint: .trailing),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Button {
                        model.onPreviewLiquidReveal?()
                    } label: {
                        HStack(spacing: 6) {
                            Text("Preview Splash ✨")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .foregroundStyle(.white)
                        .background(
                            LinearGradient(
                                colors: [violet.opacity(0.45), magenta.opacity(0.40)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    Color(red: 0.04, green: 0.045, blue: 0.075)
                    let dx1 = CGFloat(0.22 + 0.14 * sin(t * 0.55))
                    let dy1 = CGFloat(0.24 + 0.12 * cos(t * 0.45))
                    let dx2 = CGFloat(0.78 + 0.12 * cos(t * 0.48))
                    let dy2 = CGFloat(0.30 + 0.14 * sin(t * 0.62))
                    let dx3 = CGFloat(0.52 + 0.18 * sin(t * 0.38))
                    let dy3 = CGFloat(0.88 + 0.08 * cos(t * 0.50))

                    RadialGradient(
                        colors: [cyan.opacity(0.30), .clear],
                        center: UnitPoint(x: dx1, y: dy1),
                        startRadius: 10,
                        endRadius: 240
                    )
                    RadialGradient(
                        colors: [violet.opacity(0.34), .clear],
                        center: UnitPoint(x: dx2, y: dy2),
                        startRadius: 10,
                        endRadius: 260
                    )
                    RadialGradient(
                        colors: [magenta.opacity(0.26), .clear],
                        center: UnitPoint(x: dx3, y: dy3),
                        startRadius: 10,
                        endRadius: 240
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.26), cyan.opacity(0.28), violet.opacity(0.26), .white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            )
            .onContinuousHover { phase in
                guard !reduceMotion else { return }
                switch phase {
                case .active(let point):
                    let nx = Double(min(max((point.x / 520.0) - 0.5, -0.5), 0.5))
                    let ny = Double(min(max((point.y / 280.0) - 0.5, -0.5), 0.5))
                    withAnimation(.easeOut(duration: 0.14)) {
                        isHeroHovering = true
                        tiltY = nx * 18.0
                        tiltX = -ny * 14.0
                    }
                case .ended:
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                        isHeroHovering = false
                        tiltX = 0
                        tiltY = 0
                    }
                }
            }
        }
    }

    private func heroMicroBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.35), lineWidth: 0.6))
    }

    // MARK: - Interactive 2-Column Bento Feature Guide

    private var bentoFeatureGrid: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Everything Inside Dynamic Pill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.76))
                Spacer()
                Text("Click any action to try it live")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let columns = [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)]
            LazyVGrid(columns: columns, spacing: 11) {
                BentoFeatureCard(
                    symbol: "sparkles",
                    tint: Color(red: 0.0, green: 0.90, blue: 1.0),
                    title: "Liquid Glass Notch",
                    summary: "Hover for instant controls, click to pin, splash reveal.",
                    actionTitle: "Preview Splash",
                    action: { model.onPreviewLiquidReveal?() }
                )
                BentoFeatureCard(
                    symbol: "play.tv.fill",
                    tint: Color(red: 1.0, green: 0.25, blue: 0.45),
                    title: "Universal Media & Video Themes",
                    summary: "Music, Spotify, YouTube, X, LinkedIn, IG & Discord themes + speed.",
                    actionTitle: "Open Modules",
                    action: { onSelectPane(.modules) }
                )
                BentoFeatureCard(
                    symbol: "waveform",
                    tint: .mint,
                    title: "Cover-Color Silk Wave",
                    summary: "Zero-permission, zero purple dot wave matching album art.",
                    actionTitle: workspace.underNotchWaveformEnabled ? "Hide Wave" : "Show Wave",
                    action: { workspace.setUnderNotchWaveformEnabled(!workspace.underNotchWaveformEnabled) }
                )
                BentoFeatureCard(
                    symbol: "tray.and.arrow.down.fill",
                    tint: .cyan,
                    title: "File Shelf & Quick Convert",
                    summary: "Drag files in; right-click for PNG/JPEG/HEIC/PDF, Video→GIF, Zip.",
                    actionTitle: "Open Utilities",
                    action: { onSelectPane(.utilities) }
                )
                BentoFeatureCard(
                    symbol: "doc.text.viewfinder",
                    tint: Color(red: 0.65, green: 0.45, blue: 1.0),
                    title: "Clipboard + Vision OCR",
                    summary: "Search text, files, or screenshot text. Password-safe & RAM-only.",
                    actionTitle: "Open Utilities",
                    action: { onSelectPane(.utilities) }
                )
                BentoFeatureCard(
                    symbol: "eyedropper",
                    tint: Color(red: 0.98, green: 0.56, blue: 0.20),
                    title: "Color Eyedropper (#HEX)",
                    summary: "Tap any screen pixel to copy exact HEX instantly. Zero permissions.",
                    actionTitle: "Try Now",
                    action: { model.pickColor() }
                )
                BentoFeatureCard(
                    symbol: model.meetingKit.isMicMuted ? "mic.slash.fill" : "mic.fill",
                    tint: model.meetingKit.isMicMuted ? .red : .orange,
                    title: "Meeting Kit (Mic & Camera)",
                    summary: "Real-app camera/mic indicator + 1-tap global mic mute.",
                    actionTitle: model.meetingKit.isMicMuted ? "Unmute Mic" : "Toggle Mic",
                    action: { _ = model.meetingKit.toggleMicMute() }
                )
                BentoFeatureCard(
                    symbol: "airpodspro",
                    tint: .green,
                    title: "Bluetooth AirPods Popup",
                    summary: "Instant frosted popup with live L/R/Case battery rings on connect.",
                    actionTitle: "Power & Audio",
                    action: { onSelectPane(.powerAudio) }
                )
                BentoFeatureCard(
                    symbol: "externaldrive.fill",
                    tint: Color(red: 0.35, green: 0.68, blue: 1.0),
                    title: "USB Eject & Download Alerts",
                    summary: "1-tap Eject on drive mount + Reveal in Finder for downloads.",
                    actionTitle: "Open Utilities",
                    action: { onSelectPane(.utilities) }
                )
                BentoFeatureCard(
                    symbol: "app.badge.fill",
                    tint: Color(red: 1.0, green: 0.28, blue: 0.68),
                    title: "Fast App Launcher & Snippets",
                    summary: "Pin apps to the Notch Hover Hub + instant reusable text snippets.",
                    actionTitle: "Open Utilities",
                    action: { onSelectPane(.utilities) }
                )
            }
        }
    }

    private var safariStatusText: String {
        switch media.safariStatus {
        case 0: return "Automation allowed. Enable JavaScript from Apple Events in Safari."
        case -1743: return "macOS denied Safari access. Open Automation settings to enable."
        case -600: return "Open Safari, then click Check."
        case nil: return "Control active video tabs in Safari with one click."
        case let status?: return "Access check returned \(status). Reopen Safari and retry."
        }
    }

    private func modeCard(mode: PresentationMode, symbol: String, subtitle: String) -> some View {
        let selected = workspace.presentationMode == mode
        return Button {
            workspace.setPresentationMode(mode)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(selected ? .mint : .white.opacity(0.72))
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.mint)
                    }
                }
                Text(mode.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.mint.opacity(0.11) : Color.white.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.mint.opacity(0.65) : Color.white.opacity(0.09), lineWidth: selected ? 1.2 : 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func setupRow<Control: View>(
        symbol: String,
        tint: Color,
        title: String,
        detail: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control()
        }
    }
}

private struct BentoFeatureCard: View {
    let symbol: String
    let tint: Color
    let title: String
    let summary: String
    let actionTitle: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(tint.opacity(0.35), lineWidth: 0.6)
                    )
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }

            Text(summary)
                .font(.system(size: 11.2))
                .foregroundStyle(.white.opacity(0.70))
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Button(action: action) {
                Text(actionTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHovering ? .black : tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        isHovering ? tint : tint.opacity(0.14),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(
            Color.white.opacity(isHovering ? 0.08 : 0.048),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isHovering ? tint.opacity(0.55) : Color.white.opacity(0.09), lineWidth: isHovering ? 1.0 : 0.7)
        )
        .scaleEffect(isHovering ? 1.015 : 1.0)
        .onHover { hovering in
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                isHovering = hovering
            }
        }
    }
}
