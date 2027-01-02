import SwiftUI

struct SettingsControlsPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var hud: SystemHUDMonitor
    @ObservedObject var developerAPI: LocalDeveloperAPI

    init(model: ActivityModel, workspace: WorkspacePreferences) {
        self.model = model
        self.workspace = workspace
        self.hud = model.hud
        self.developerAPI = model.developerAPI
    }

    var body: some View {
        CyberHeroBanner(
            icon: "keyboard.fill",
            title: "Controls",
            subtitle: "Configure global shortcuts, Knock double-tap, HUD styles, and trackpad gestures.",
            accent: Color(red: 0.44, green: 0.46, blue: 1.0),
            secondaryAccent: CyberPalette.auroraViolet
        )

        CyberGlassCard(
            title: "Shortcuts & Knock",
            subtitle: "Instant keyboard triggers without touching the trackpad.",
            icon: "command",
            accent: CyberPalette.auroraViolet,
            interactiveTilt: false
        ) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Command palette")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                    Text("Optional — Quick Actions are also inside Settings.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.54))
                }
                Spacer()
                CyberStatusChip(
                    text: workspace.commandPaletteShortcut.displayString,
                    color: CyberPalette.auroraCyan,
                    icon: "command"
                )
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberMenuPicker(
                "Double-tap modifier (Knock)",
                selection: Binding(
                    get: { workspace.knockModifier },
                    set: { workspace.setKnockModifier($0) }
                ),
                options: KnockModifier.allCases.map { mod in
                    (value: mod, label: mod == .off ? "Off" : "\(mod.symbol) \(mod.title)")
                },
                accent: CyberPalette.auroraViolet,
                subtitle: "Quickly tap a modifier key twice to toggle Dynamic Pill."
            )
        }

        MultiTapSettingsCard(multiTap: model.multiTap)

        CyberGlassCard(
            title: "HUD & Indicators",
            icon: "gauge.with.dots.needle.33percent",
            accent: CyberPalette.neonSky,
            interactiveTilt: false
        ) {
            HStack(spacing: 10) {
                CyberSegmentedPicker(
                    selection: Binding(
                        get: { workspace.altHUDStyle },
                        set: { workspace.setAltHUDStyle($0) }
                    ),
                    options: AltHUDStyle.allCases.map { (value: $0, label: $0.title) },
                    accent: CyberPalette.neonSky
                )
                CyberPillButton("Preview HUD", icon: "eye.fill", accent: CyberPalette.auroraCyan) {
                    model.showBriefNotice("Volume 68%", symbol: "speaker.wave.2.fill", color: CyberPalette.auroraCyan, seconds: 1.8)
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "capslock.fill",
                title: "Show Caps Lock HUD",
                subtitle: "Brief indicator when Caps Lock toggles (suppressed in password fields).",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { workspace.capsLockHUDEnabled },
                    set: { workspace.setCapsLockHUDEnabled($0) }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "speaker.slash.circle.fill",
                title: "Replace macOS Native Volume & Brightness HUD",
                subtitle: "Swallows media keys via Accessibility so only Dynamic Pill's notch HUD appears (zero duplicate HUD).",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { hud.replaceNativeHUD },
                    set: { hud.setReplaceNativeHUD($0) }
                )
            )

            if hud.replaceNativeHUD {
                HStack(spacing: 8) {
                    if hud.mediaKeyTapActive {
                        CyberStatusChip(
                            text: "ACTIVE",
                            color: CyberPalette.neonMint,
                            icon: "checkmark.shield.fill"
                        )
                        Text("Intercepting media keys")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.58))
                    } else {
                        CyberStatusChip(
                            text: "NEEDS ACCESSIBILITY",
                            color: CyberPalette.neonAmber,
                            icon: "exclamationmark.shield.fill"
                        )
                        CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                            hud.openAccessibilitySettings()
                        }
                        CyberPillButton("Recheck", icon: "arrow.clockwise", accent: CyberPalette.neonSky) {
                            hud.refreshMediaKeyTapStatus()
                        }
                    }
                    Spacer()
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            Text("Third-party Notification Center banners (WhatsApp, Mail, Slack) cannot be redirected via public macOS APIs — use the Local Developer API (POST 127.0.0.1:\(developerAPI.port)/v1/notify) for custom app alerts into the notch.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.52))
                .fixedSize(horizontal: false, vertical: true)
        }

        PillSwipeSettingsCard()

        CyberGlassCard(
            title: "Connect Media Player",
            icon: "play.circle.fill",
            accent: CyberPalette.auroraCyan
        ) {
            HStack {
                Menu("Connect player…") {
                    ForEach(model.media.connectablePlayers, id: \.self) { id in
                        Button(model.media.playerName(id)) {
                            model.media.connect(id)
                        }
                    }
                }
                Spacer()
            }
            Text("Browser playback speed uses the active tab and requires JavaScript from Apple Events.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))
        }
    }
}
