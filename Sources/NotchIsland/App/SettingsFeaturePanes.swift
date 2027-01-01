import AppKit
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
    @AppStorage(GesturePreferences.tracksKey) private var tracks = true
    @AppStorage(GesturePreferences.volumeKey) private var volume = true
    @AppStorage(GesturePreferences.reverseTracksKey) private var reverseTracks = false
    @AppStorage(GesturePreferences.reverseVolumeKey) private var reverseVolume = false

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

    @State private var newTitle = ""
    @State private var newTrigger = ""
    @State private var newBody = ""

    init(model: ActivityModel) {
        self.model = model
        self.m3 = model.m3
        self.meetingKit = model.meetingKit
        self.snippets = model.snippets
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
