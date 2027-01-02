import AppKit
import ApplicationServices
import SwiftUI

// MARK: - Modules

struct SettingsModulesPane: View {
    @AppStorage("allowPlaybackAnalysis") private var analyzePlayback = false
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences

    var body: some View {
        let inPriority = workspace.orderMode == .automaticPriority
        let order = inPriority ? workspace.automaticPriorityOrder : workspace.fixedOrder

        CyberHeroBanner(
            icon: "square.grid.2x2.fill",
            title: "Modules",
            subtitle: "Enable, pin, reorder, or detach individual live workspace modules.",
            accent: CyberPalette.neonAmber,
            secondaryAccent: Color(red: 0.96, green: 0.42, blue: 0.14),
            badge: "LIVE"
        )

        CyberGlassCard(
            title: inPriority ? "Priority Order & Modules" : "Module Order & Visibility",
            subtitle: inPriority ? "Higher modules win compact notch space automatically." : "Drag-free arrow ordering for the resting notch.",
            icon: "list.bullet.indent",
            accent: CyberPalette.neonAmber,
            interactiveTilt: false
        ) {
            ForEach(Array(order.enumerated()), id: \.element) { index, id in
                moduleRow(id: id, index: index, total: order.count, inPriority: inPriority)
                if index < order.count - 1 {
                    subtleHairline
                }
            }
        }

        CyberGlassCard(
            title: "Music & Lyrics",
            subtitle: "Sync lyrics or opt into live hover FFT spectrum analysis.",
            icon: "music.note",
            accent: CyberPalette.auroraPink
        ) {
            CyberToggleRow(
                icon: "quote.bubble.fill",
                title: "Synchronized lyrics button",
                subtitle: "Show the karaoke lyrics toggle on dedicated music players.",
                accent: CyberPalette.auroraPink,
                isOn: Binding(
                    get: { model.lyricsEnabled },
                    set: { model.setLyricsEnabled($0) }
                )
            )
            subtleHairline
            CyberToggleRow(
                icon: "waveform",
                title: "Audio-reactive bars on hover",
                subtitle: "Away from the pill, bars animate using playback timing without audio capture.",
                accent: CyberPalette.neonMint,
                isOn: $analyzePlayback
            )
        }
    }

    private var subtleHairline: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 1)
    }

    private func moduleRow(id: WorkspaceModuleID, index: Int, total: Int, inPriority: Bool) -> some View {
        let enabled = workspace.isEnabled(id)
        let always = workspace.alwaysShow(id)
        let accent: Color = enabled ? CyberPalette.neonMint : Color.white.opacity(0.42)

        return HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent.opacity(enabled ? 0.24 : 0.08))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(accent.opacity(enabled ? 0.48 : 0.16), lineWidth: 0.7)
                Image(systemName: id.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 26, height: 26)

            Text(id.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(enabled ? Color.white.opacity(0.95) : Color.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 4)

            if id.hasExpandedTab && enabled {
                let detached = workspace.isDetached(id)
                CyberPillButton(
                    detached ? "Re-attach" : "Detach",
                    icon: detached ? "arrow.down.left.square" : "arrow.up.right.square",
                    accent: CyberPalette.auroraCyan
                ) {
                    workspace.toggleDetached(id)
                }
            }

            if enabled {
                CyberPillButton(
                    always ? "Pinned" : "Auto",
                    icon: always ? "pin.fill" : "sparkles",
                    accent: always ? CyberPalette.neonAmber : CyberPalette.neonSky
                ) {
                    workspace.setAlwaysShow(!always, for: id)
                }
            }

            HStack(spacing: 2) {
                Button {
                    workspace.moveModule(id, offset: -1, inPriorityOrder: inPriority)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .foregroundStyle(index == 0 ? Color.white.opacity(0.22) : Color.white.opacity(0.76))
                .disabled(index == 0)

                Button {
                    workspace.moveModule(id, offset: 1, inPriorityOrder: inPriority)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .foregroundStyle(index == total - 1 ? Color.white.opacity(0.22) : Color.white.opacity(0.76))
                .disabled(index == total - 1)
            }

            Toggle(id.title, isOn: Binding(
                get: { enabled },
                set: { workspace.setEnabled($0, for: id) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(CyberPalette.neonMint)
        }
    }
}

// MARK: - Controls

struct SettingsControlsPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var hud: SystemHUDMonitor
    @ObservedObject var developerAPI: LocalDeveloperAPI
    @AppStorage(GesturePreferences.tracksKey) private var tracks = true
    @AppStorage(GesturePreferences.volumeKey) private var volume = true
    @AppStorage(GesturePreferences.reverseTracksKey) private var reverseTracks = false
    @AppStorage(GesturePreferences.reverseVolumeKey) private var reverseVolume = false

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

        CyberGlassCard(
            title: "Two-Finger Swipes",
            subtitle: "Scroll naturally on the pill to skip tracks or adjust volume.",
            icon: "hand.draw.fill",
            accent: CyberPalette.neonMint
        ) {
            CyberToggleRow(
                icon: "arrow.left.arrow.right",
                title: "Enable track swipes",
                accent: CyberPalette.neonMint,
                isOn: $tracks
            )
            CyberToggleRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Invert track swipes",
                accent: CyberPalette.neonSky,
                isOn: $reverseTracks
            )
            .disabled(!tracks)
            .opacity(tracks ? 1.0 : 0.45)

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "arrow.up.arrow.down",
                title: "Enable volume swipes",
                accent: CyberPalette.neonMint,
                isOn: $volume
            )
            CyberToggleRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Invert volume swipes",
                accent: CyberPalette.neonSky,
                isOn: $reverseVolume
            )
            .disabled(!volume)
            .opacity(volume ? 1.0 : 0.45)
        }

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

// MARK: - Power & Audio

struct SettingsPowerAudioPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var audioOutputs: AudioOutputSwitcher
    @ObservedObject var peripherals: PeripheralBatteryMonitor
    @ObservedObject var battery: BatteryMonitor

    init(model: ActivityModel, workspace: WorkspacePreferences) {
        self.model = model
        self.workspace = workspace
        self.keepAwake = model.keepAwake
        self.audioOutputs = model.audioOutputs
        self.peripherals = model.peripherals
        self.battery = model.battery
    }

    var body: some View {
        CyberHeroBanner(
            icon: "battery.100.bolt",
            title: "Power & Audio",
            subtitle: "Manage Keep Awake, audio outputs, battery alerts, and wireless peripherals.",
            accent: CyberPalette.neonMint,
            secondaryAccent: CyberPalette.auroraCyan,
            badge: keepAwake.isActive ? "AWAKE" : nil
        )

        CyberGlassCard(
            title: "Keep Awake",
            subtitle: "Prevent display sleep using a clean public IOKit assertion.",
            icon: "cup.and.saucer.fill",
            accent: CyberPalette.neonMint,
            badge: keepAwake.isActive ? "ACTIVE" : nil,
            interactiveTilt: false
        ) {
            CyberToggleRow(
                icon: "bolt.shield.fill",
                title: "Keep display awake",
                subtitle: "Automatically released when turned off or on app exit.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { keepAwake.isActive },
                    set: { keepAwake.setEnabled($0) }
                )
            )
            if battery.hasBattery {
                HStack {
                    CyberPillButton("macOS Battery Settings", icon: "battery.100", accent: CyberPalette.neonSky) {
                        battery.openBatterySettings()
                    }
                    Spacer()
                }
            }
        }

        CyberGlassCard(
            title: "Audio Output",
            icon: "hifispeaker.fill",
            accent: CyberPalette.auroraCyan
        ) {
            if audioOutputs.devices.isEmpty {
                Text("No output devices reported.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                AudioOutputDefaultRow(
                    detail: audioOutputs.recommendedDefaultDetail,
                    isActive: audioOutputs.isUsingRecommendedDefault
                ) {
                    _ = audioOutputs.selectDefault()
                }
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                ForEach(audioOutputs.devices) { device in
                    audioDeviceRow(device)
                }
            }
        }

        CyberGlassCard(
            title: "Battery Alerts",
            icon: "battery.75percent",
            accent: CyberPalette.neonAmber
        ) {
            CyberToggleRow(
                icon: "percent",
                title: "Always show battery % when idle",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { model.alwaysShowBattery },
                    set: { model.setIdleBattery($0) }
                )
            )

            HStack(spacing: 12) {
                Text("Full charge alert threshold")
                    .font(.system(size: 12.5))
                    .frame(width: 170, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(workspace.fullChargeThreshold) },
                        set: { workspace.setFullChargeThreshold(Int($0.rounded())) }
                    ),
                    in: Double(WorkspacePreferences.fullChargeThresholdRange.lowerBound)...Double(WorkspacePreferences.fullChargeThresholdRange.upperBound),
                    step: 1
                )
                .tint(CyberPalette.neonAmber)
                CyberStatusChip(text: "\(workspace.fullChargeThreshold)%", color: CyberPalette.neonAmber)
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "speaker.wave.2.fill",
                title: "Play sound on low battery",
                accent: CyberPalette.neonCoral,
                isOn: Binding(
                    get: { workspace.lowBatterySoundEnabled },
                    set: { workspace.setLowBatterySoundEnabled($0) }
                )
            )
        }

        CyberGlassCard(
            title: "Magic Peripherals",
            subtitle: "Bluetooth Mouse, Keyboard, and Trackpad battery levels.",
            icon: "keyboard.badge.ellipsis",
            accent: CyberPalette.neonSky
        ) {
            HStack(spacing: 12) {
                Text("Low battery alert threshold")
                    .font(.system(size: 12.5))
                    .frame(width: 170, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(workspace.lowPeripheralBatteryThreshold) },
                        set: { workspace.setLowPeripheralBatteryThreshold(Int($0.rounded())) }
                    ),
                    in: Double(WorkspacePreferences.lowPeripheralBatteryThresholdRange.lowerBound)...Double(WorkspacePreferences.lowPeripheralBatteryThresholdRange.upperBound),
                    step: 1
                )
                .tint(CyberPalette.neonSky)
                CyberStatusChip(text: "\(workspace.lowPeripheralBatteryThreshold)%", color: CyberPalette.neonSky)
            }

            if peripherals.peripherals.isEmpty {
                Text("No Apple wireless peripherals detected.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                ForEach(peripherals.peripherals) { device in
                    peripheralRow(device)
                }
            }
        }
    }

    private func audioDeviceRow(_ device: AudioOutputDevice) -> some View {
        let color: Color = device.isDefault ? CyberPalette.neonMint : Color.white.opacity(0.60)
        return Button {
            _ = audioOutputs.select(device)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: device.symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 22)
                Text(device.name)
                    .font(.system(size: 12.5, weight: device.isDefault ? .semibold : .regular))
                    .foregroundStyle(Color.white.opacity(device.isDefault ? 0.96 : 0.78))
                Spacer()
                if device.isDefault {
                    CyberStatusChip(text: "ACTIVE", color: CyberPalette.neonMint, icon: "checkmark")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(device.isDefault ? CyberPalette.neonMint.opacity(0.10) : Color.white.opacity(0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(device.isDefault ? CyberPalette.neonMint.opacity(0.30) : Color.clear, lineWidth: 0.75)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(device.isDefault ? .isSelected : [])
    }

    private func peripheralRow(_ device: PeripheralBattery) -> some View {
        let low = device.percentage <= workspace.lowPeripheralBatteryThreshold
        let ringColor: Color = low ? CyberPalette.neonCoral : (device.percentage <= 50 ? CyberPalette.neonAmber : CyberPalette.neonMint)
        let fraction = min(1.0, max(0.0, Double(device.percentage) / 100.0))

        return HStack(spacing: 10) {
            Image(systemName: device.kind.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ringColor)
                .frame(width: 22)
            Text(device.name)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.92))
            Spacer()
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(device.percentage)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(ringColor)
            }
            .frame(width: 30, height: 30)
        }
    }
}

private struct AudioOutputDefaultRow: View {
    let detail: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let accent: Color = isActive ? CyberPalette.neonMint : CyberPalette.auroraCyan
        let fillOpacity: Double = isActive ? (isHovered ? 0.14 : 0.10) : (isHovered ? 0.12 : 0.06)
        let borderOpacity: Double = isActive ? (isHovered ? 0.50 : 0.34) : (isHovered ? 0.45 : 0.24)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        return Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(isHovered ? 0.24 : 0.16))
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(accent.opacity(isHovered ? 0.58 : 0.38), lineWidth: 0.75)
                    Image(systemName: isActive ? "speaker.wave.2.circle.fill" : "arrow.counterclockwise.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text("System Default")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(isActive ? 0.96 : 0.92))
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(isActive ? 0.62 : 0.56))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 8)

                if isActive {
                    CyberStatusChip(text: "ACTIVE", color: CyberPalette.neonMint, icon: "checkmark")
                } else {
                    CyberStatusChip(text: "DEFAULT", color: CyberPalette.auroraCyan)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(shape.fill(accent.opacity(fillOpacity)))
            .overlay(shape.strokeBorder(accent.opacity(borderOpacity), lineWidth: 0.8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("System Default, \(detail)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
    }
}

// MARK: - Utilities

struct SettingsUtilitiesPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var m3: WorkspaceM3Settings
    @ObservedObject var meetingKit: MeetingSurvivalController
    @ObservedObject var snippets: SnippetsAndLauncherStore
    @ObservedObject var teleprompter: TeleprompterController
    @ObservedObject var focusTimer: FocusTimerController
    @ObservedObject var shortcuts: ShortcutsRunner
    @ObservedObject var cleaningLock: KeyboardCleaningLock
    @ObservedObject var calendar: CalendarUpcomingController
    @ObservedObject var cameraMirror: CameraMirrorController
    @ObservedObject var windowSnapper: WindowSnapper
    @ObservedObject var aiUsage: AIUsageTracker
    @ObservedObject var developerAPI: LocalDeveloperAPI
    @ObservedObject var reminders: RemindersController
    @ObservedObject var keystrokeHUD: KeystrokeHUDController
    @ObservedObject var terminal: NotchTerminalController
    @ObservedObject var cameraGuard: CameraGuardController
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    @ObservedObject var menuBarSeparator: MenuBarSeparatorController
    @ObservedObject var systemPulse: SystemPulseController
    @ObservedObject var screenCapture: ScreenCaptureController
    @ObservedObject var quietHours: FocusQuietHoursController
    @ObservedObject var windowDragSnap: WindowDragSnapMonitor
    @ObservedObject var haptics: HapticFeedbackManager

    @State private var newTitle = ""
    @State private var newTrigger = ""
    @State private var newBody = ""
    @State private var copiedDevAPIItem: String?
    @State private var showAIProviderForm = false
    @State private var editingAIProviderID: UUID?
    @State private var aiFormName = ""
    @State private var aiFormSymbol = "cpu.fill"
    @State private var aiFormLogFolder = ""
    @State private var aiFormManualInput = ""
    @State private var aiFormManualOutput = ""
    @State private var aiFormManualNote = ""

    init(model: ActivityModel) {
        self.model = model
        self.m3 = model.m3
        self.meetingKit = model.meetingKit
        self.snippets = model.snippets
        self.teleprompter = model.teleprompter
        self.focusTimer = model.focusTimer
        self.shortcuts = model.shortcuts
        self.cleaningLock = model.cleaningLock
        self.calendar = model.calendar
        self.cameraMirror = model.cameraMirror
        self.windowSnapper = model.windowSnapper
        self.aiUsage = model.aiUsage
        self.developerAPI = model.developerAPI
        self.reminders = model.reminders
        self.keystrokeHUD = model.keystrokeHUD
        self.terminal = model.terminal
        self.cameraGuard = model.cameraGuard
        self.idleAnimation = model.idleAnimation
        self.menuBarSeparator = model.menuBarSeparator
        self.systemPulse = model.systemPulse
        self.screenCapture = model.screenCapture
        self.quietHours = model.quietHours
        self.windowDragSnap = model.windowDragSnap
        self.haptics = model.haptics
    }

    var body: some View {
        CyberHeroBanner(
            icon: "wand.and.stars",
            title: "Utilities",
            subtitle: "Clipboard OCR, screenshots, downloads, alerts, snippets, and pinned apps.",
            accent: CyberPalette.auroraPink,
            secondaryAccent: CyberPalette.auroraViolet,
            badge: "PRIVACY-FIRST"
        )

        CyberGlassCard(
            title: "Shelf, Capture & Alerts",
            icon: "tray.and.arrow.down.fill",
            accent: CyberPalette.auroraCyan,
            interactiveTilt: false
        ) {
            CyberToggleRow(
                icon: "doc.text.viewfinder",
                title: "Clipboard History + Vision OCR (memory only)",
                subtitle: "Password-manager entries are excluded automatically; never saved to disk.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { m3.clipboardHistoryEnabled },
                    set: { m3.setClipboardHistoryEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "camera.viewfinder",
                title: "Screenshot Auto-Stage",
                subtitle: "Drop newly captured screenshots straight into the File Shelf.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { m3.screenshotAutoStageEnabled },
                    set: { m3.setScreenshotAutoStageEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "arrow.down.circle.fill",
                title: "Download Finished Alerts",
                subtitle: "Notify with a 1-tap Reveal in Finder chip when downloads complete.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { m3.downloadAlertsEnabled },
                    set: { m3.setDownloadAlertsEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "externaldrive.fill",
                title: "USB / DMG Mount Alerts",
                subtitle: "Show a 1-tap Eject chip when external drives or disk images mount.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { m3.usbMountAlertsEnabled },
                    set: { m3.setUSBMountAlertsEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "mic.fill",
                title: "Meeting Kit (Camera/Mic dot & Mute, 0 purple dot)",
                subtitle: "Ignores system daemons; mutes default input cleanly via CoreAudio.",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { m3.meetingKitEnabled },
                    set: { m3.setMeetingKitEnabled($0) }
                )
            )
        }

        CyberGlassCard(
            title: "Quick Tools",
            icon: "eyedropper",
            accent: CyberPalette.auroraPink
        ) {
            HStack(spacing: 10) {
                CyberPillButton("Pick Color (#HEX)", icon: "eyedropper", accent: CyberPalette.auroraCyan, style: .primary) {
                    model.pickColor()
                }
                CyberPillButton(
                    meetingKit.isMicMuted ? "Unmute Microphones" : "Mute All Microphones",
                    icon: meetingKit.isMicMuted ? "mic.fill" : "mic.slash.fill",
                    accent: meetingKit.isMicMuted ? CyberPalette.neonCoral : CyberPalette.neonAmber,
                    style: .glass
                ) {
                    _ = meetingKit.toggleMicMute()
                }
                Spacer()
            }
        }

        CyberGlassCard(
            title: "Text Snippets",
            subtitle: "Reusable text pasted straight to your clipboard in one click.",
            icon: "text.quote",
            accent: CyberPalette.neonMint
        ) {
            if snippets.snippets.isEmpty {
                Text("No snippets saved yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                ForEach(snippets.snippets) { snippet in
                    snippetRow(snippet)
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Title", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                    TextField("Trigger (e.g. /sig)", text: $newTrigger)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 150)
                }
                TextField("Snippet text…", text: $newBody)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    let canAdd = !newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && !newBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    CyberPillButton("Add Snippet", icon: "plus", accent: CyberPalette.neonMint, style: canAdd ? .primary : .glass) {
                        guard canAdd, snippets.addSnippet(title: newTitle, trigger: newTrigger, body: newBody) != nil else { return }
                        newTitle = ""
                        newTrigger = ""
                        newBody = ""
                    }
                    .disabled(!canAdd)
                    .opacity(canAdd ? 1.0 : 0.45)
                }
            }
        }

        CyberGlassCard(
            title: "Pinned Apps",
            subtitle: "Opens in 1 tap from the Notch Apps Hub →",
            icon: "app.badge.fill",
            accent: CyberPalette.auroraViolet
        ) {
            if snippets.pinnedApps.isEmpty {
                Text("Pin your favorite apps here so they splash out beside the notch in one click.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                ForEach(snippets.pinnedApps) { app in
                    pinnedAppRow(app)
                }
            }
            HStack {
                Text("Opens in 1 tap from the Notch Apps Hub →")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.52))
                Spacer()
                CyberPillButton("Add App…", icon: "plus.app.fill", accent: CyberPalette.auroraViolet, style: .primary) {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.allowedContentTypes = [.applicationBundle]
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = snippets.addApp(url: url)
                    }
                }
            }
        }

        teleprompterCard
        focusStudioCard
        shortcutsCard
        cleaningLockCard
        calendarCard
        cameraMirrorCard
        windowSnappingCard
        aiUsageCard
        developerAPICard
        remindersCard
        keystrokeHUDCard
        terminalCard
        cameraGuardCard
        idleAnimationCard
        menuBarHideCard
        systemPulseCard
        screenCaptureCard
        quietHoursCard
        hapticsAndAlertsCard
    }

    private var teleprompterCard: some View {
        CyberGlassCard(
            title: "Teleprompter",
            subtitle: "Below-camera scrolling script overlay with screen-share stealth.",
            icon: "text.viewfinder",
            accent: CyberPalette.neonSky,
            badge: teleprompter.isVisible ? "OPEN" : nil
        ) {
            utilityStepperRow(
                label: "Speed",
                valueText: "\(Int(teleprompter.speedWPM.rounded())) WPM",
                accent: CyberPalette.neonSky,
                canDecrement: teleprompter.speedWPM > TeleprompterController.speedRange.lowerBound,
                canIncrement: teleprompter.speedWPM < TeleprompterController.speedRange.upperBound,
                onDecrement: {
                    teleprompter.speedWPM = TeleprompterController.clampedSpeed(teleprompter.speedWPM - 15)
                },
                onIncrement: {
                    teleprompter.speedWPM = TeleprompterController.clampedSpeed(teleprompter.speedWPM + 15)
                }
            )

            utilityStepperRow(
                label: "Font size",
                valueText: "\(Int(teleprompter.fontSize.rounded())) pt",
                accent: CyberPalette.neonSky,
                canDecrement: teleprompter.fontSize > TeleprompterController.fontSizeRange.lowerBound,
                canIncrement: teleprompter.fontSize < TeleprompterController.fontSizeRange.upperBound,
                onDecrement: {
                    teleprompter.fontSize = TeleprompterController.clampedFontSize(teleprompter.fontSize - 2)
                },
                onIncrement: {
                    teleprompter.fontSize = TeleprompterController.clampedFontSize(teleprompter.fontSize + 2)
                }
            )

            HStack(spacing: 12) {
                Text("Opacity")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.90))
                    .frame(width: 140, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { teleprompter.opacity },
                        set: { teleprompter.opacity = TeleprompterController.clampedOpacity($0) }
                    ),
                    in: TeleprompterController.opacityRange,
                    step: 0.01
                )
                .tint(CyberPalette.neonSky)
                CyberStatusChip(
                    text: "\(Int((teleprompter.opacity * 100).rounded()))%",
                    color: CyberPalette.neonSky
                )
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "eye.slash.fill",
                title: "Hide from screen share",
                subtitle: "Sets window sharingType to none during calls and recordings.",
                accent: CyberPalette.auroraViolet,
                isOn: $teleprompter.stealthFromScreenShare
            )

            HStack {
                CyberPillButton(
                    teleprompter.isVisible ? "Hide Teleprompter" : "Open Teleprompter",
                    icon: teleprompter.isVisible ? "eye.slash.fill" : "play.rectangle.fill",
                    accent: CyberPalette.neonSky,
                    style: teleprompter.isVisible ? .glass : .primary
                ) {
                    teleprompter.toggleVisibility()
                }
                Spacer()
            }
        }
    }

    private var focusStudioCard: some View {
        CyberGlassCard(
            title: "Focus Studio",
            subtitle: "Pomodoro cadence, audio cues, and daily focus streak.",
            icon: "timer",
            accent: CyberPalette.neonAmber
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(
                    text: "\(focusTimer.todayFocusMinutes)m today",
                    color: CyberPalette.neonAmber,
                    icon: "clock.fill"
                )
                CyberStatusChip(
                    text: "\(focusTimer.currentStreakDays)d streak",
                    color: CyberPalette.neonMint,
                    icon: "flame.fill"
                )
                Spacer()
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Auto-cycle breaks",
                subtitle: "Advances to short or long break after focus sessions complete.",
                accent: CyberPalette.neonAmber,
                isOn: $focusTimer.autoCycle
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "speaker.wave.2.fill",
                title: "Completion sound",
                subtitle: "Plays a subtle chime when a focus or break countdown ends.",
                accent: CyberPalette.neonMint,
                isOn: $focusTimer.playCompletionSound
            )
        }
    }

    private var shortcutsCard: some View {
        let pinnedList = shortcuts.availableShortcuts.filter { shortcuts.isPinned($0) }
        let unpinnedList = shortcuts.availableShortcuts.filter { !shortcuts.isPinned($0) }
        let ordered = pinnedList + unpinnedList

        return CyberGlassCard(
            title: "Apple Shortcuts",
            subtitle: "On-demand discovery and 1-tap runner — zero background polling.",
            icon: "bolt.square.fill",
            accent: CyberPalette.neonMint,
            badge: shortcuts.runningShortcut != nil ? "RUNNING" : nil
        ) {
            HStack(spacing: 10) {
                CyberPillButton(
                    shortcuts.isRefreshing ? "Refreshing…" : "Refresh Shortcuts",
                    icon: "arrow.clockwise",
                    accent: CyberPalette.neonMint,
                    style: .glass
                ) {
                    Task { await shortcuts.refresh() }
                }
                .disabled(shortcuts.isRefreshing)
                .opacity(shortcuts.isRefreshing ? 0.6 : 1.0)

                if shortcuts.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
            }

            if let error = shortcuts.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            if ordered.isEmpty {
                Text("Click Refresh Shortcuts to discover your macOS Shortcuts.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                ForEach(ordered, id: \.self) { name in
                    shortcutRow(name)
                }
            }
        }
    }

    private func shortcutRow(_ name: String) -> some View {
        let pinned = shortcuts.isPinned(name)
        let isRunningThis = shortcuts.runningShortcut == name
        let busy = shortcuts.runningShortcut != nil

        return HStack(spacing: 8) {
            Image(systemName: pinned ? "pin.fill" : "bolt.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pinned ? CyberPalette.neonAmber : CyberPalette.neonMint.opacity(0.80))
                .frame(width: 18)

            Text(name)
                .font(.system(size: 12.5, weight: pinned ? .semibold : .regular))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 6)

            CyberPillButton(
                pinned ? "Unpin" : "Pin",
                icon: pinned ? "pin.slash" : "pin",
                accent: pinned ? CyberPalette.neonAmber : CyberPalette.neonSky
            ) {
                shortcuts.togglePin(name)
            }

            CyberPillButton(
                isRunningThis ? "Running…" : "Run",
                icon: isRunningThis ? nil : "play.fill",
                accent: CyberPalette.neonMint,
                style: pinned ? .primary : .glass
            ) {
                Task { _ = await shortcuts.run(name) }
            }
            .disabled(busy)
            .opacity(busy && !isRunningThis ? 0.50 : 1.0)
        }
        .padding(.vertical, 2)
    }

    private var cleaningLockCard: some View {
        let trusted = AXIsProcessTrusted() && !cleaningLock.permissionDenied
        let statusText = trusted
            ? "ACCESSIBILITY READY"
            : (cleaningLock.permissionDenied ? "PERMISSION DENIED" : "ACCESSIBILITY NEEDED")
        let statusColor = trusted ? CyberPalette.neonMint : CyberPalette.neonCoral

        return CyberGlassCard(
            title: "Keyboard Cleaning Lock",
            subtitle: "Temporarily blocks keystrokes while keeping your trackpad active.",
            icon: "keyboard.badge.eye",
            accent: CyberPalette.auroraViolet,
            badge: cleaningLock.isLocked ? "LOCKED" : nil
        ) {
            HStack(spacing: 10) {
                CyberStatusChip(
                    text: statusText,
                    color: statusColor,
                    icon: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                )
                Spacer()
                if !trusted {
                    CyberPillButton(
                        "Open Accessibility Settings",
                        icon: "gear",
                        accent: CyberPalette.neonAmber
                    ) {
                        cleaningLock.openAccessibilitySettings()
                    }
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            utilityStepperRow(
                label: "Default duration",
                valueText: "\(cleaningLock.defaultDuration)s",
                accent: CyberPalette.auroraViolet,
                canDecrement: cleaningLock.defaultDuration > KeyboardCleaningLock.minDurationSeconds,
                canIncrement: cleaningLock.defaultDuration < KeyboardCleaningLock.maxDurationSeconds,
                onDecrement: {
                    cleaningLock.defaultDuration = KeyboardCleaningLock.clampedDuration(cleaningLock.defaultDuration - 15)
                },
                onIncrement: {
                    cleaningLock.defaultDuration = KeyboardCleaningLock.clampedDuration(cleaningLock.defaultDuration + 15)
                }
            )

            HStack(spacing: 10) {
                if cleaningLock.isLocked {
                    CyberPillButton(
                        "Unlock Now",
                        icon: "lock.open.fill",
                        accent: CyberPalette.neonMint,
                        style: .primary
                    ) {
                        cleaningLock.unlock()
                    }
                } else {
                    CyberPillButton(
                        "Lock Now",
                        icon: "lock.fill",
                        accent: CyberPalette.auroraViolet,
                        style: .primary
                    ) {
                        _ = cleaningLock.start()
                    }
                }
                Text("Press ⌘⎋ anytime to unlock immediately.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
                Spacer()
            }
        }
    }

    private func utilityStepperRow(
        label: String,
        valueText: String,
        accent: Color,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.90))
                .frame(width: 140, alignment: .leading)

            Spacer()

            Button(action: onDecrement) {
                Image(systemName: "minus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(canDecrement ? Color.white.opacity(0.90) : Color.white.opacity(0.30))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(canDecrement ? 0.08 : 0.03), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(canDecrement ? 0.16 : 0.07), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .accessibilityLabel("Decrease \(label)")

            CyberStatusChip(text: valueText, color: accent)
                .frame(minWidth: 68)

            Button(action: onIncrement) {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(canIncrement ? Color.white.opacity(0.90) : Color.white.opacity(0.30))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(canIncrement ? 0.08 : 0.03), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(canIncrement ? 0.16 : 0.07), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .accessibilityLabel("Increase \(label)")
        }
    }

    private var calendarCard: some View {
        let statusText: String
        let statusColor: Color
        switch calendar.accessState {
        case .authorized:
            statusText = "AUTHORIZED"
            statusColor = CyberPalette.neonMint
        case .denied:
            statusText = "ACCESS DENIED"
            statusColor = CyberPalette.neonCoral
        case .notDetermined:
            statusText = "ON DEMAND"
            statusColor = CyberPalette.neonSky
        }

        return CyberGlassCard(
            title: "Calendar Up Next",
            subtitle: "Read-only EventKit preview with one-tap meeting join.",
            icon: "calendar",
            accent: CyberPalette.neonSky,
            badge: (calendar.isEnabled && calendar.accessState == .authorized) ? "LIVE" : nil
        ) {
            CyberToggleRow(
                icon: "calendar.badge.clock",
                title: "Enable Calendar Up Next",
                subtitle: "Requests access only when toggled on; zero polling when off.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { calendar.isEnabled },
                    set: { calendar.setEnabled($0) }
                )
            )

            HStack(spacing: 8) {
                CyberStatusChip(text: statusText, color: statusColor)
                Spacer()
                if calendar.accessState == .denied {
                    CyberPillButton("Open Calendar Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        calendar.openCalendarSettings()
                    }
                } else if calendar.isEnabled && calendar.accessState == .authorized {
                    CyberPillButton("Refresh", icon: "arrow.clockwise", accent: CyberPalette.neonSky) {
                        calendar.refresh()
                    }
                }
            }

            if let error = calendar.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            if let next = calendar.nextEvent {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.94))
                            .lineLimit(1)
                        Text(next.relativeLabel(now: Date()))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.56))
                    }
                    Spacer(minLength: 8)
                    if next.meetingURL != nil {
                        CyberPillButton(
                            next.meetingProvider ?? "Join",
                            icon: "video.fill",
                            accent: CyberPalette.neonMint,
                            style: .primary
                        ) {
                            calendar.join(next)
                        }
                    }
                }
            }
        }
    }

    private var cameraMirrorCard: some View {
        let statusText: String
        let statusColor: Color
        switch cameraMirror.permissionState {
        case .authorized:
            statusText = "AUTHORIZED"
            statusColor = CyberPalette.neonMint
        case .denied:
            statusText = "PERMISSION DENIED"
            statusColor = CyberPalette.neonCoral
        case .notDetermined:
            statusText = "ON DEMAND"
            statusColor = CyberPalette.neonSky
        }

        return CyberGlassCard(
            title: "Camera Mirror",
            subtitle: "Pre-call mirrored preview below the notch; closes LED immediately.",
            icon: "camera.fill",
            accent: CyberPalette.auroraCyan,
            badge: cameraMirror.isOpen ? "OPEN" : nil
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(text: statusText, color: statusColor)
                Spacer()
                if cameraMirror.permissionState == .denied {
                    CyberPillButton("Open Camera Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        cameraMirror.openCameraSettings()
                    }
                }
            }

            if let error = cameraMirror.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            HStack {
                CyberPillButton(
                    cameraMirror.isOpen ? "Close Mirror" : "Open Mirror",
                    icon: cameraMirror.isOpen ? "video.slash.fill" : "camera.fill",
                    accent: CyberPalette.auroraCyan,
                    style: cameraMirror.isOpen ? .glass : .primary
                ) {
                    cameraMirror.toggle()
                }
                Spacer()
            }
        }
    }

    private var windowSnappingCard: some View {
        let trusted = AXIsProcessTrusted() && !windowSnapper.permissionDenied
        let statusText = trusted
            ? "ACCESSIBILITY READY"
            : (windowSnapper.permissionDenied ? "PERMISSION DENIED" : "ACCESSIBILITY NEEDED")
        let statusColor = trusted ? CyberPalette.neonMint : CyberPalette.neonCoral

        return CyberGlassCard(
            title: "Window Snapping",
            subtitle: "Snap the frontmost window via Accessibility — zero polling.",
            icon: "uiwindow.split.2x1",
            accent: CyberPalette.auroraViolet
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(
                    text: statusText,
                    color: statusColor,
                    icon: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                )
                Spacer()
                if !trusted {
                    CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        windowSnapper.openAccessibilitySettings()
                    }
                }
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                ForEach(WindowSnapZone.allCases) { zone in
                    Button {
                        _ = windowSnapper.snapFrontmostWindow(to: zone)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: zone.symbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(zone.title)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.white.opacity(0.90))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(CyberPalette.auroraViolet.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(CyberPalette.auroraViolet.opacity(0.28), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let error = windowSnapper.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "arrow.up.to.line.compact",
                title: "Drag window to top notch to snap",
                subtitle: "Opt-in passive drag monitor reveals the 6-zone Obsidian Titanium strip.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { windowDragSnap.isEnabled },
                    set: { windowDragSnap.setEnabled($0) }
                )
            )
            if windowDragSnap.permissionDenied {
                HStack {
                    CyberStatusChip(text: "PERMISSION DENIED", color: CyberPalette.neonCoral, icon: "exclamationmark.shield.fill")
                    Spacer()
                    CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        windowDragSnap.openAccessibilitySettings()
                    }
                }
            }
        }
    }

    private var aiUsageCard: some View {
        CyberGlassCard(
            title: "AI Usage (Local Only)",
            subtitle: "Scans local logs on demand — zero network calls or invented quotas.",
            icon: "sparkles",
            accent: CyberPalette.neonAmber
        ) {
            HStack(spacing: 10) {
                CyberPillButton(
                    aiUsage.isRefreshing ? "Scanning…" : "Refresh Local Logs",
                    icon: "arrow.clockwise",
                    accent: CyberPalette.neonAmber
                ) {
                    Task { await aiUsage.refresh() }
                }
                .disabled(aiUsage.isRefreshing)
                .opacity(aiUsage.isRefreshing ? 0.6 : 1.0)

                if aiUsage.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()

                CyberPillButton(
                    showAIProviderForm ? "Close Form" : "+ Add Provider",
                    icon: showAIProviderForm ? "xmark" : "plus",
                    accent: CyberPalette.auroraCyan,
                    style: showAIProviderForm ? .glass : .primary
                ) {
                    if showAIProviderForm {
                        resetAIProviderForm()
                    } else {
                        editingAIProviderID = nil
                        aiFormName = ""
                        aiFormSymbol = "cpu.fill"
                        aiFormLogFolder = ""
                        aiFormManualInput = ""
                        aiFormManualOutput = ""
                        aiFormManualNote = ""
                        showAIProviderForm = true
                    }
                }
            }

            if showAIProviderForm {
                aiCustomProviderForm
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            ForEach(aiUsage.providers) { provider in
                aiProviderRow(provider)
            }
        }
    }

    private var aiCustomProviderForm: some View {
        let canSave = AIUsageTracker.sanitizedCustomName(aiFormName) != nil
        return VStack(alignment: .leading, spacing: 9) {
            Text(editingAIProviderID == nil ? "Add Custom AI Provider" : "Edit Custom AI Provider")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))

            TextField("Provider name (e.g. Gemini CLI, Ollama, Windsurf)", text: $aiFormName)
                .textFieldStyle(.roundedBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AIUsageTracker.allowedCustomSymbols, id: \.self) { symbol in
                        let selected = aiFormSymbol == symbol
                        Button {
                            aiFormSymbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(selected ? CyberPalette.obsidian : Color.white.opacity(0.84))
                                .frame(width: 28, height: 28)
                                .background(
                                    selected ? CyberPalette.auroraCyan : Color.white.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? CyberPalette.auroraCyan : Color.white.opacity(0.14), lineWidth: 0.7)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Icon \(symbol)")
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Local JSONL log folder (optional)", text: $aiFormLogFolder)
                    .textFieldStyle(.roundedBorder)
                CyberPillButton("Choose…", icon: "folder", accent: CyberPalette.neonSky) {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        aiFormLogFolder = url.path
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Manual input tokens", text: $aiFormManualInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Manual output tokens", text: $aiFormManualOutput)
                    .textFieldStyle(.roundedBorder)
            }

            TextField("Note (optional)", text: $aiFormManualNote)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                Spacer()
                CyberPillButton("Cancel", accent: Color.white.opacity(0.75)) {
                    resetAIProviderForm()
                }
                CyberPillButton("Save", icon: "checkmark", accent: CyberPalette.neonMint, style: canSave ? .primary : .glass) {
                    saveAIProviderForm()
                }
                .disabled(!canSave)
                .opacity(canSave ? 1.0 : 0.45)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(CyberPalette.auroraCyan.opacity(0.24), lineWidth: 0.75)
        )
    }

    private func beginEditingAIProvider(id: UUID) {
        guard let config = aiUsage.customProviderConfig(for: id) else { return }
        editingAIProviderID = config.id
        aiFormName = config.name
        aiFormSymbol = config.symbol
        aiFormLogFolder = config.logFolderPath ?? ""
        aiFormManualInput = config.manualInputTokens > 0 ? "\(config.manualInputTokens)" : ""
        aiFormManualOutput = config.manualOutputTokens > 0 ? "\(config.manualOutputTokens)" : ""
        aiFormManualNote = config.manualNote ?? ""
        showAIProviderForm = true
    }

    private func resetAIProviderForm() {
        showAIProviderForm = false
        editingAIProviderID = nil
        aiFormName = ""
        aiFormSymbol = "cpu.fill"
        aiFormLogFolder = ""
        aiFormManualInput = ""
        aiFormManualOutput = ""
        aiFormManualNote = ""
    }

    private func saveAIProviderForm() {
        guard let cleanName = AIUsageTracker.sanitizedCustomName(aiFormName) else { return }
        let trimmedFolder = aiFormLogFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder: String? = trimmedFolder.isEmpty ? nil : trimmedFolder
        let inTokens = max(0, Int(aiFormManualInput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
        let outTokens = max(0, Int(aiFormManualOutput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
        let trimmedNote = aiFormManualNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let note: String? = trimmedNote.isEmpty ? nil : trimmedNote

        if let editID = editingAIProviderID {
            let updated = CustomAIProviderConfig(
                id: editID,
                name: cleanName,
                symbol: aiFormSymbol,
                logFolderPath: folder,
                manualInputTokens: inTokens,
                manualOutputTokens: outTokens,
                manualNote: note
            )
            aiUsage.updateCustomProvider(updated)
        } else {
            _ = aiUsage.addCustomProvider(
                name: cleanName,
                symbol: aiFormSymbol,
                logFolderPath: folder,
                manualInputTokens: inTokens,
                manualOutputTokens: outTokens,
                manualNote: note
            )
        }
        resetAIProviderForm()
        Task { await aiUsage.refresh() }
    }

    private func aiProviderRow(_ provider: AIProviderUsage) -> some View {
        let chipText: String
        let chipColor: Color
        let detailText: String
        switch provider.status {
        case .observedLocal(let input, let output, let cacheRead, let sessions, let estCost):
            let total = input + output + cacheRead
            chipText = "\(Self.compactTokenString(total)) tok"
            chipColor = CyberPalette.neonMint
            let costPart = estCost.map { String(format: " · est. $%.2f", $0) } ?? ""
            detailText = "\(sessions) sessions\(costPart) · \(provider.detailNote)"
        case .detectedNoLogs:
            chipText = "NO LOGS"
            chipColor = CyberPalette.neonSky
            detailText = provider.detailNote
        case .notDetected:
            chipText = "NOT DETECTED"
            chipColor = Color.white.opacity(0.48)
            detailText = provider.detailNote
        }

        return HStack(spacing: 10) {
            Image(systemName: provider.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(chipColor)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(provider.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                    if provider.isCustom {
                        CyberStatusChip(text: "CUSTOM", color: CyberPalette.auroraCyan)
                    }
                }
                Text(detailText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.54))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            CyberStatusChip(text: chipText, color: chipColor)
            if provider.isCustom, let customID = provider.customConfigID {
                Button {
                    beginEditingAIProvider(id: customID)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(CyberPalette.neonSky.opacity(0.85))
                .accessibilityLabel("Edit \(provider.title)")

                Button {
                    if editingAIProviderID == customID {
                        resetAIProviderForm()
                    }
                    aiUsage.removeCustomProvider(id: customID)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(CyberPalette.neonCoral.opacity(0.80))
                .accessibilityLabel("Remove \(provider.title)")
            }
        }
        .padding(.vertical, 2)
    }

    private static func compactTokenString(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    private var developerAPICard: some View {
        let badge = developerAPI.isRunning ? "127.0.0.1:\(developerAPI.port)" : "OFF"
        return CyberGlassCard(
            title: "Local Developer API",
            subtitle: "Loopback-only HTTP notifications. Disabled by default.",
            icon: "chevron.left.forwardslash.chevron.right",
            accent: CyberPalette.neonMint,
            badge: badge
        ) {
            CyberToggleRow(
                icon: "network",
                title: "Enable Local Developer API",
                subtitle: "Binds strictly to 127.0.0.1 and requires a Bearer token.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { developerAPI.isEnabled },
                    set: { developerAPI.setEnabled($0) }
                )
            )

            utilityStepperRow(
                label: "Port",
                valueText: "\(developerAPI.port)",
                accent: CyberPalette.neonMint,
                canDecrement: developerAPI.port > LocalDeveloperAPI.minPort,
                canIncrement: developerAPI.port < LocalDeveloperAPI.maxPort,
                onDecrement: {
                    if developerAPI.port > LocalDeveloperAPI.minPort {
                        developerAPI.port = LocalDeveloperAPI.clampedPort(developerAPI.port - 1)
                    }
                },
                onIncrement: {
                    if developerAPI.port < LocalDeveloperAPI.maxPort {
                        developerAPI.port = LocalDeveloperAPI.clampedPort(developerAPI.port + 1)
                    }
                }
            )

            HStack(spacing: 8) {
                CyberStatusChip(
                    text: "127.0.0.1:\(developerAPI.port)",
                    color: developerAPI.isRunning ? CyberPalette.neonMint : CyberPalette.neonSky
                )
                CyberStatusChip(
                    text: "\(developerAPI.requestCount) reqs",
                    color: CyberPalette.auroraCyan
                )
                if let copied = copiedDevAPIItem {
                    CyberStatusChip(text: "Copied \(copied)", color: CyberPalette.neonMint, icon: "checkmark")
                }
                Spacer()
            }

            HStack(spacing: 8) {
                CyberPillButton("Copy Token", icon: "key.fill", accent: CyberPalette.neonSky) {
                    copyDevAPIValue(developerAPI.bearerToken, label: "token")
                }
                CyberPillButton("Copy curl Example", icon: "terminal.fill", accent: CyberPalette.auroraCyan) {
                    let curl = """
                    curl -sS -X POST http://127.0.0.1:\(developerAPI.port)/v1/notify -H "Authorization: Bearer \(developerAPI.bearerToken)" -H "Content-Type: application/json" -d '{"title":"Build finished","subtitle":"All tests passed","symbol":"checkmark.circle.fill"}'
                    """
                    copyDevAPIValue(curl, label: "curl")
                }
                CyberPillButton("Regenerate Token", icon: "arrow.triangle.2.circlepath", accent: CyberPalette.neonAmber) {
                    developerAPI.regenerateToken()
                }
                Spacer()
            }

            if let error = developerAPI.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    private func copyDevAPIValue(_ value: String, label: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(value, forType: .string)
        copiedDevAPIItem = label
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if copiedDevAPIItem == label {
                copiedDevAPIItem = nil
            }
        }
    }

    private var remindersCard: some View {
        let statusText: String
        let statusColor: Color
        switch reminders.accessState {
        case .authorized:
            statusText = "AUTHORIZED"
            statusColor = CyberPalette.neonMint
        case .denied:
            statusText = "ACCESS DENIED"
            statusColor = CyberPalette.neonCoral
        case .notDetermined:
            statusText = "ON DEMAND"
            statusColor = CyberPalette.neonSky
        }

        return CyberGlassCard(
            title: "Apple Reminders",
            subtitle: "Opt-in EventKit due list and quick capture — zero polling.",
            icon: "checklist",
            accent: CyberPalette.neonSky,
            badge: (reminders.isEnabled && reminders.accessState == .authorized) ? "LIVE" : nil
        ) {
            CyberToggleRow(
                icon: "list.bullet.circle.fill",
                title: "Enable Apple Reminders",
                subtitle: "Requests permission only when toggled on.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { reminders.isEnabled },
                    set: { reminders.setEnabled($0) }
                )
            )

            HStack(spacing: 8) {
                CyberStatusChip(text: statusText, color: statusColor)
                CyberStatusChip(
                    text: "\(reminders.reminders.count) due",
                    color: CyberPalette.auroraCyan
                )
                Spacer()
                if reminders.accessState == .denied {
                    CyberPillButton("Open Reminders Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        reminders.openRemindersSettings()
                    }
                } else if reminders.isEnabled && reminders.accessState == .authorized {
                    CyberPillButton(
                        reminders.isRefreshing ? "Refreshing…" : "Refresh",
                        icon: "arrow.clockwise",
                        accent: CyberPalette.neonSky
                    ) {
                        reminders.refresh()
                    }
                    .disabled(reminders.isRefreshing)
                }
            }

            if let error = reminders.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    private var keystrokeHUDCard: some View {
        let trusted = AXIsProcessTrusted() && !keystrokeHUD.permissionDenied
        let statusText = trusted
            ? "ACCESSIBILITY READY"
            : (keystrokeHUD.permissionDenied ? "PERMISSION DENIED" : "ACCESSIBILITY NEEDED")
        let statusColor = trusted ? CyberPalette.neonMint : CyberPalette.neonCoral

        return CyberGlassCard(
            title: "Keystroke HUD",
            subtitle: "Floating keycap display for demos — automatically hides in password fields.",
            icon: "keyboard.fill",
            accent: CyberPalette.auroraViolet,
            badge: keystrokeHUD.isEnabled ? "ON" : "OFF"
        ) {
            CyberToggleRow(
                icon: "command.square.fill",
                title: "Enable Keystroke HUD",
                subtitle: "Off by default; pauses immediately when Secure Input is active.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { keystrokeHUD.isEnabled },
                    set: { keystrokeHUD.setEnabled($0) }
                )
            )

            CyberToggleRow(
                icon: "character.cursor.ibeam",
                title: "Show plain characters",
                subtitle: "Off keeps only shortcut chords and special keys visible.",
                accent: CyberPalette.neonSky,
                isOn: $keystrokeHUD.showPlainCharacters
            )

            HStack(spacing: 8) {
                CyberStatusChip(
                    text: statusText,
                    color: statusColor,
                    icon: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                )
                if keystrokeHUD.isSecureInputActive {
                    CyberStatusChip(
                        text: "SECURE INPUT ACTIVE",
                        color: CyberPalette.neonAmber,
                        icon: "lock.shield.fill"
                    )
                }
                Spacer()
                if !trusted {
                    CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        keystrokeHUD.openAccessibilitySettings()
                    }
                }
            }
        }
    }

    private var terminalCard: some View {
        let shellName = URL(fileURLWithPath: terminal.currentShell).lastPathComponent
        return CyberGlassCard(
            title: "Notch Terminal",
            subtitle: "On-demand interactive PTY shell — never spawns until started.",
            icon: "terminal.fill",
            accent: CyberPalette.neonMint,
            badge: terminal.isRunning ? "RUNNING" : "IDLE"
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(text: shellName, color: CyberPalette.auroraCyan, icon: "terminal")
                CyberStatusChip(
                    text: terminal.isRunning ? "RUNNING" : "STOPPED",
                    color: terminal.isRunning ? CyberPalette.neonMint : Color.white.opacity(0.55)
                )
                Spacer()
                CyberPillButton(
                    terminal.isRunning ? "Stop Shell" : "Start Shell",
                    icon: terminal.isRunning ? "stop.fill" : "play.fill",
                    accent: terminal.isRunning ? CyberPalette.neonCoral : CyberPalette.neonMint,
                    style: terminal.isRunning ? .destructive : .primary
                ) {
                    if terminal.isRunning {
                        terminal.stop()
                    } else {
                        terminal.start()
                    }
                }
            }

            if let error = terminal.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    private var cameraGuardCard: some View {
        CyberGlassCard(
            title: "Camera Guard",
            subtitle: "Logs camera activation events using public macOS sensor notifications.",
            icon: "video.badge.checkmark",
            accent: CyberPalette.neonAmber,
            badge: cameraGuard.isCameraInUse ? "ACTIVE" : (cameraGuard.isEnabled ? "WATCHING" : "OFF")
        ) {
            CyberToggleRow(
                icon: "eye.trianglebadge.exclamationmark",
                title: "Enable Camera Guard alerts",
                subtitle: "Alerts only when toggled on; never accesses camera video frames.",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { cameraGuard.isEnabled },
                    set: { cameraGuard.setEnabled($0) }
                )
            )

            Text(cameraGuard.capabilityNote)
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))

            HStack(spacing: 8) {
                CyberStatusChip(
                    text: cameraGuard.isCameraInUse ? "CAMERA ACTIVE" : "IDLE",
                    color: cameraGuard.isCameraInUse ? CyberPalette.neonMint : Color.white.opacity(0.55)
                )
                CyberStatusChip(
                    text: "\(cameraGuard.events.count) events",
                    color: CyberPalette.neonSky
                )
                Spacer()
                CyberPillButton("Clear Log", icon: "trash", accent: CyberPalette.neonCoral) {
                    cameraGuard.clearLog()
                }
                .disabled(cameraGuard.events.isEmpty)
                .opacity(cameraGuard.events.isEmpty ? 0.5 : 1.0)
                CyberPillButton("Open Privacy Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                    cameraGuard.openCameraPrivacySettings()
                }
            }
        }
    }

    private var idleAnimationCard: some View {
        CyberGlassCard(
            title: "Closed-Notch Idle Animation",
            subtitle: "Calm vector animation or safe JSON / Lottie spec fallback.",
            icon: "sparkles.tv",
            accent: CyberPalette.auroraPink
        ) {
            HStack(spacing: 12) {
                ZStack {
                    Capsule()
                        .fill(Color.black)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
                    IdleNotchAnimationView(spec: idleAnimation.spec, isActive: true, size: 16)
                }
                .frame(width: 72, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(idleAnimation.spec.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                    CyberStatusChip(text: idleAnimation.spec.style.rawValue.uppercased(), color: CyberPalette.auroraPink)
                }

                Spacer()

                CyberPillButton("Import JSON / Lottie…", icon: "square.and.arrow.down", accent: CyberPalette.auroraPink, style: .primary) {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.allowedContentTypes = [.json]
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = idleAnimation.importFile(url: url)
                    }
                }

                CyberPillButton("Reset", icon: "arrow.counterclockwise", accent: CyberPalette.neonSky) {
                    idleAnimation.reset()
                }
            }

            if let error = idleAnimation.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    private var menuBarHideCard: some View {
        CyberGlassCard(
            title: "Menu-Bar Icon Hiding",
            subtitle: "Bartender-style chevron & collapsible separator using public NSStatusItem APIs.",
            icon: "menubar.rectangle",
            accent: CyberPalette.auroraCyan,
            badge: menuBarSeparator.isEnabled ? (menuBarSeparator.iconsHidden ? "HIDDEN" : "SHOWN") : "OFF"
        ) {
            CyberToggleRow(
                icon: "eye.slash",
                title: "Enable Menu-Bar Separator",
                subtitle: "Off by default; removes both status items cleanly when turned off.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { menuBarSeparator.isEnabled },
                    set: { menuBarSeparator.setEnabled($0) }
                )
            )

            if menuBarSeparator.isEnabled {
                CyberToggleRow(
                    icon: "chevron.left.to.line",
                    title: "Hide left icons",
                    subtitle: "⌘-drag menu-bar icons left of the | separator to collapse them.",
                    accent: CyberPalette.neonSky,
                    isOn: Binding(
                        get: { menuBarSeparator.iconsHidden },
                        set: { menuBarSeparator.setHidden($0) }
                    )
                )

                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

                HStack(spacing: 8) {
                    Text("Auto-Rehide")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.90))
                    Spacer()
                    ForEach(MenuBarSeparatorController.autoRehidePresets, id: \.self) { seconds in
                        let selected = menuBarSeparator.autoRehideSeconds == seconds
                        let label = seconds == 0 ? "Off" : "\(seconds)s"
                        Button {
                            menuBarSeparator.setAutoRehideSeconds(seconds)
                        } label: {
                            Text(label)
                                .font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(selected ? CyberPalette.obsidian : Color.white.opacity(0.82))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(
                                    selected ? CyberPalette.neonSky : Color.white.opacity(0.07),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? CyberPalette.neonSky : Color.white.opacity(0.14), lineWidth: 0.7)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            } else {
                Text("Enable to place a | separator and chevron in the menu bar, then ⌘-drag icons left of | to hide them.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
            }
        }
    }

    private var systemPulseCard: some View {
        let latest = systemPulse.latest
        let cpuText = latest.map { "\($0.cpuPercent)%" } ?? "—"
        let memText = latest.map { "\($0.memoryPercent)%" } ?? "—"
        let rxText = latest.map { SystemPulseController.formatThroughput(bytesPerSec: $0.rxBytesPerSec) } ?? "0 B/s"
        let txText = latest.map { SystemPulseController.formatThroughput(bytesPerSec: $0.txBytesPerSec) } ?? "0 B/s"

        return CyberGlassCard(
            title: "System Pulse",
            subtitle: "Live CPU, memory, and network stats via Mach & getifaddrs.",
            icon: "waveform.path.ecg",
            accent: CyberPalette.neonMint
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(text: "CPU \(cpuText)", color: CyberPalette.neonMint, icon: "cpu")
                CyberStatusChip(text: "RAM \(memText)", color: CyberPalette.neonSky, icon: "memorychip")
                CyberStatusChip(text: "Rx \(rxText)", color: CyberPalette.auroraCyan, icon: "arrow.down")
                CyberStatusChip(text: "Tx \(txText)", color: CyberPalette.neonAmber, icon: "arrow.up")
                Spacer()
            }

            HStack {
                CyberPillButton("Sample Now", icon: "arrow.clockwise", accent: CyberPalette.neonMint, style: .primary) {
                    systemPulse.sampleNow()
                }
                Text("Continuous polling runs only while Tools → Pulse is open.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
                Spacer()
            }
        }
    }

    private var screenCaptureCard: some View {
        CyberGlassCard(
            title: "One-Tap Screen Capture",
            subtitle: "Captures directly to clipboard and File Shelf via /usr/sbin/screencapture.",
            icon: "camera.viewfinder",
            accent: CyberPalette.neonSky,
            badge: screenCapture.isCapturing ? "CAPTURING" : nil
        ) {
            HStack(spacing: 8) {
                ForEach(ScreenCaptureMode.allCases) { mode in
                    CyberPillButton(
                        mode.title,
                        icon: mode.symbol,
                        accent: CyberPalette.neonSky,
                        style: mode == .selection ? .primary : .glass
                    ) {
                        Task { _ = await screenCapture.capture(mode: mode, tray: model.tray) }
                    }
                    .disabled(screenCapture.isCapturing)
                    .opacity(screenCapture.isCapturing ? 0.55 : 1.0)
                }
                if screenCapture.isCapturing {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
            }

            if let error = screenCapture.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    private var quietHoursCard: some View {
        let schedule = quietHours.schedule
        let startText = String(format: "%02d:%02d", schedule.startHour, schedule.startMinute)
        let endText = String(format: "%02d:%02d", schedule.endHour, schedule.endMinute)
        let isQuiet = quietHours.shouldSuppressAlert(priority: .normal)

        return CyberGlassCard(
            title: "Quiet Hours & FaceTime",
            subtitle: "Suppress non-critical notch alerts on schedule or manually.",
            icon: "moon.fill",
            accent: CyberPalette.auroraViolet,
            badge: isQuiet ? "QUIET" : nil
        ) {
            CyberToggleRow(
                icon: "bell.slash.fill",
                title: "Manual quiet mute",
                subtitle: "Suppresses normal alerts immediately.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { quietHours.manualQuietMode },
                    set: { quietHours.setManualQuietMode($0) }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "clock.badge.moon",
                title: "Scheduled quiet hours",
                subtitle: "Supports overnight (22:00 → 07:00) and same-day windows.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { schedule.isEnabled },
                    set: { enabled in
                        var updated = schedule
                        updated.isEnabled = enabled
                        quietHours.updateSchedule(updated)
                    }
                )
            )

            utilityStepperRow(
                label: "Start hour",
                valueText: startText,
                accent: CyberPalette.neonSky,
                canDecrement: true,
                canIncrement: true,
                onDecrement: {
                    var updated = schedule
                    updated.startHour = (schedule.startHour + 23) % 24
                    quietHours.updateSchedule(updated)
                },
                onIncrement: {
                    var updated = schedule
                    updated.startHour = (schedule.startHour + 1) % 24
                    quietHours.updateSchedule(updated)
                }
            )

            utilityStepperRow(
                label: "End hour",
                valueText: endText,
                accent: CyberPalette.neonSky,
                canDecrement: true,
                canIncrement: true,
                onDecrement: {
                    var updated = schedule
                    updated.endHour = (schedule.endHour + 23) % 24
                    quietHours.updateSchedule(updated)
                },
                onIncrement: {
                    var updated = schedule
                    updated.endHour = (schedule.endHour + 1) % 24
                    quietHours.updateSchedule(updated)
                }
            )

            CyberToggleRow(
                icon: "exclamationmark.triangle.fill",
                title: "Allow critical alerts only",
                subtitle: "Lets low-battery alerts break through quiet hours.",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { schedule.allowCriticalOnly },
                    set: { allow in
                        var updated = schedule
                        updated.allowCriticalOnly = allow
                        quietHours.updateSchedule(updated)
                    }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            Text(quietHours.callIslandNote)
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))

            HStack {
                CyberPillButton("Open FaceTime", icon: "video.fill", accent: CyberPalette.neonMint) {
                    quietHours.openFaceTime()
                }
                Spacer()
            }
        }
    }

    private var hapticsAndAlertsCard: some View {
        CyberGlassCard(
            title: "Haptics & Alert Categories",
            subtitle: "Control trackpad haptic ticks and choose which notch alerts appear.",
            icon: "bell.badge.fill",
            accent: CyberPalette.neonMint
        ) {
            CyberToggleRow(
                icon: "hand.tap.fill",
                title: "Trackpad haptics",
                subtitle: "Subtle alignment and level-change ticks for notch interactions.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { haptics.hapticsEnabled },
                    set: { haptics.setHapticsEnabled($0) }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            ForEach(AlertCategory.allCases) { category in
                CyberToggleRow(
                    icon: category.symbol,
                    title: category.title,
                    accent: category == .trackChange ? CyberPalette.auroraPink : CyberPalette.neonSky,
                    isOn: Binding(
                        get: { haptics.isAlertEnabled(category) },
                        set: { haptics.setAlertEnabled($0, for: category) }
                    )
                )
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            HStack {
                Spacer()
                CyberPillButton("Reset Defaults", icon: "arrow.counterclockwise", accent: CyberPalette.neonSky) {
                    haptics.resetDefaults()
                }
            }
        }
    }

    private func snippetRow(_ snippet: TextSnippet) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(snippet.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                    if !snippet.trigger.isEmpty {
                        CyberStatusChip(text: snippet.trigger, color: CyberPalette.neonMint)
                    }
                }
                Text(snippet.body)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.56))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            CyberPillButton("Paste", icon: "doc.on.clipboard", accent: CyberPalette.neonMint) {
                _ = snippets.pasteSnippet(snippet)
            }
            Button {
                snippets.removeSnippet(id: snippet.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(CyberPalette.neonCoral.opacity(0.75))
            .accessibilityLabel("Delete \(snippet.title)")
        }
        .padding(.vertical, 3)
    }

    private func pinnedAppRow(_ app: PinnedApp) -> some View {
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        return HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                Text(app.bundleID.isEmpty ? app.path : app.bundleID)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.52))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            CyberPillButton("Open", icon: "arrow.up.forward.app", accent: CyberPalette.auroraCyan) {
                snippets.openApp(app)
            }
            CyberPillButton("Remove", accent: CyberPalette.neonCoral, style: .destructive) {
                snippets.removeApp(id: app.id)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Quick Actions

struct SettingsActionsPane: View {
    @ObservedObject var model: ActivityModel
    @State private var query = ""

    private var actions: [WorkspaceAction] {
        let callbacks = WorkspaceActionRegistry.HostCallbacks(
            openPanel: { model.onOpenCommandPalette?() },
            openTab: { tab in model.selectTab(tab) },
            openSettings: { SettingsWindow.shared.show(model, initialPane: .general) },
            openBattery: { SettingsWindow.shared.show(model, initialPane: .powerAudio) }
        )
        let all = WorkspaceActionRegistry.actions(for: model, host: callbacks)
        return WorkspaceActionRegistry.filter(actions: all, query: query)
    }

    var body: some View {
        CyberHeroBanner(
            icon: "magnifyingglass",
            title: "Quick Actions",
            subtitle: "Search and run every Dynamic Pill command without memorizing shortcuts.",
            accent: CyberPalette.neonSky,
            secondaryAccent: CyberPalette.auroraViolet
        )

        CyberGlassCard(accent: CyberPalette.neonSky) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(CyberPalette.neonSky)
                TextField("Search actions, tools, snippets, pinned apps…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.white.opacity(0.50))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.06), in: Capsule())
            .overlay(Capsule().strokeBorder(CyberPalette.neonSky.opacity(0.32), lineWidth: 0.8))

            Text("Every action is clickable right here — shortcut \(model.workspace.commandPaletteShortcut.displayString) is purely optional.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))
        }

        CyberGlassCard(
            title: "Available Actions",
            icon: "bolt.fill",
            accent: CyberPalette.auroraCyan,
            badge: "\(actions.count)"
        ) {
            if actions.isEmpty {
                Text("No matching actions.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                ForEach(actions) { action in
                    CyberActionRow(action: action)
                }
            }
        }
    }
}

private struct CyberActionRow: View {
    let action: WorkspaceAction
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let iconColor: Color = action.isEnabled ? CyberPalette.auroraCyan : Color.white.opacity(0.35)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        Button {
            action.handler()
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconColor.opacity(isHovering && action.isEnabled ? 0.22 : 0.12))
                    Image(systemName: action.systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(iconColor)
                }
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(action.isEnabled ? Color.white.opacity(0.95) : Color.white.opacity(0.46))
                        .lineLimit(1)
                    if let detail = action.isEnabled ? action.subtitle : (action.disabledReason ?? action.subtitle) {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(action.isEnabled ? Color.white.opacity(0.56) : CyberPalette.neonAmber.opacity(0.86))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let module = action.moduleID {
                    CyberStatusChip(text: module.title, color: CyberPalette.neonSky)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(shape.fill(isHovering && action.isEnabled ? Color.white.opacity(0.08) : Color.clear))
            .overlay(shape.strokeBorder(isHovering && action.isEnabled ? CyberPalette.auroraCyan.opacity(0.32) : Color.clear, lineWidth: 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!action.isEnabled)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovering = hovering
                }
            }
        }
    }
}

// MARK: - About

struct SettingsAboutPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var updater: UpdateManager

    var body: some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"

        CyberHeroBanner(
            icon: "sparkles",
            title: "Dynamic Pill",
            subtitle: "Native SwiftUI Dynamic Island & utility hub tuned for Apple silicon.",
            accent: CyberPalette.auroraCyan,
            secondaryAccent: CyberPalette.neonSky,
            badge: "v\(version)"
        )

        CyberGlassCard(
            title: "Engine Pillars",
            icon: "cpu.fill",
            accent: CyberPalette.neonMint,
            interactiveTilt: false
        ) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 118), spacing: 8, alignment: .leading)],
                alignment: .leading,
                spacing: 8
            ) {
                CyberStatusChip(text: "MIT LICENSE", color: CyberPalette.neonMint, icon: "doc.text.fill")
                CyberStatusChip(text: "ZERO PURPLE DOT", color: CyberPalette.auroraCyan, icon: "shield.checkered")
                CyberStatusChip(text: "0% IDLE CPU", color: CyberPalette.neonSky, icon: "bolt.fill")
                CyberStatusChip(text: "APPLE SILICON", color: CyberPalette.auroraViolet, icon: "cpu")
            }
        }

        CyberGlassCard(
            title: "Updates",
            icon: "arrow.down.circle.fill",
            accent: CyberPalette.auroraCyan
        ) {
            CyberToggleRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Check for updates automatically",
                subtitle: "Queries GitHub Releases securely in the background.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { updater.autoCheckUpdates },
                    set: { updater.setAutoCheckUpdates($0) }
                )
            )
            HStack(spacing: 10) {
                CyberPillButton("Check for Updates…", icon: "arrow.down.circle", accent: CyberPalette.auroraCyan, style: .primary) {
                    updater.checkForUpdates(userInitiated: true)
                }
                Spacer()
                updateStatusChip
            }
        }

        CyberGlassCard(
            title: "App Lifecycle",
            icon: "power",
            accent: CyberPalette.neonCoral
        ) {
            HStack(spacing: 10) {
                CyberPillButton("Refresh Music", icon: "arrow.clockwise", accent: CyberPalette.neonSky) {
                    model.media.retryMusic()
                }
                Spacer()
                CyberPillButton("Quit Dynamic Pill", icon: "power", accent: CyberPalette.neonCoral, style: .destructive) {
                    if let quit = model.onRequestQuit {
                        quit()
                    } else {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusChip: some View {
        switch updater.phase {
        case .idle:
            EmptyView()
        case .checking:
            CyberStatusChip(text: "CHECKING…", color: CyberPalette.neonSky)
        case .upToDate:
            CyberStatusChip(text: "UP TO DATE", color: CyberPalette.neonMint, icon: "checkmark")
        case .available(let release):
            CyberStatusChip(text: "v\(release.version.description) AVAILABLE", color: CyberPalette.neonMint, icon: "arrow.down.circle.fill")
        case .downloading(_, let progress):
            CyberStatusChip(text: "DOWNLOADING \(Int((progress * 100).rounded()))%", color: CyberPalette.auroraCyan)
        case .verifying:
            CyberStatusChip(text: "VERIFYING…", color: CyberPalette.auroraCyan)
        case .installing:
            CyberStatusChip(text: "INSTALLING…", color: CyberPalette.auroraCyan)
        case .readyInFinder:
            CyberStatusChip(text: "DMG READY", color: CyberPalette.neonMint, icon: "checkmark")
        case .error(let message, _):
            CyberStatusChip(text: message, color: CyberPalette.neonAmber)
        }
    }
}
