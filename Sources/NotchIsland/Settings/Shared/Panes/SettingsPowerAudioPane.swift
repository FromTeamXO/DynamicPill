import SwiftUI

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
