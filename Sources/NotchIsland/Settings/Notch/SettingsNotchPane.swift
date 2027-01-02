import SwiftUI

struct SettingsNotchPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences

    var body: some View {
        let displays = DisplayResolver.connectedDisplays()
        let activeDisplay = DisplayResolver.resolve(
            displays: displays,
            selection: workspace.displaySelection,
            preferredID: workspace.preferredDisplayID
        ).first ?? displays.first

        CyberHeroBanner(
            icon: "sparkles",
            title: "Notch & Liquid",
            subtitle: "Calibrate notch geometry, wing padding, waveform glow, and splash reveal.",
            accent: CyberPalette.auroraCyan,
            secondaryAccent: CyberPalette.auroraViolet,
            badge: "PHYSICS"
        )

        if let activeDisplay {
            let metrics = DeviceDisplayProfile.resolveMetrics(
                for: activeDisplay,
                mode: workspace.deviceProfilePreset,
                override: workspace.override(for: activeDisplay.id),
                defaultWingPadding: workspace.notchWingPadding,
                defaultMaxWidth: workspace.notchMaxWidth,
                defaultCapsuleHeight: workspace.capsuleHeight,
                defaultCornerRadius: workspace.capsuleCornerRadius,
                defaultFloatingTopInset: workspace.floatingTopInset
            )

            CyberGlassCard(title: "Detected Hardware", icon: "display", accent: CyberPalette.neonMint, badge: "LIVE", interactiveTilt: false) {
                CyberStatusChip(text: metrics.summary, color: CyberPalette.neonMint, icon: "cpu")
                CyberMenuPicker(
                    "Device profile",
                    selection: Binding(
                        get: { workspace.deviceProfilePreset },
                        set: { workspace.setDeviceProfilePreset($0) }
                    ),
                    options: DeviceProfilePreset.allCases.map { ($0, $0.title) },
                    accent: CyberPalette.neonMint
                )
                let currentOverride = workspace.override(for: activeDisplay.id)
                HStack(spacing: 18) {
                    manualMetricStepper(
                        label: "Notch width",
                        isAuto: currentOverride?.notchWidth == nil,
                        value: Int((currentOverride?.notchWidth ?? Double(metrics.notchWidth)).rounded()),
                        range: 120...420
                    ) { newVal in
                        var next = currentOverride ?? CustomDisplayMetrics()
                        next.notchWidth = Double(newVal)
                        workspace.setDisplayOverride(next, for: activeDisplay.id)
                    }
                    manualMetricStepper(
                        label: "Notch height",
                        isAuto: currentOverride?.notchHeight == nil,
                        value: Int((currentOverride?.notchHeight ?? Double(metrics.notchHeight)).rounded()),
                        range: 28...64
                    ) { newVal in
                        var next = currentOverride ?? CustomDisplayMetrics()
                        next.notchHeight = Double(newVal)
                        workspace.setDisplayOverride(next, for: activeDisplay.id)
                    }
                }
            }
        }

        CyberGlassCard(title: "Capsule Size & Shape", icon: "rectangle.topthird.inset.filled", accent: CyberPalette.auroraCyan, interactiveTilt: false) {
            CyberSegmentedPicker(
                selection: Binding(
                    get: { workspace.notchSizePreset },
                    set: { workspace.applyNotchSizePreset($0) }
                ),
                options: NotchSizePreset.allCases.map { ($0, $0.title) },
                accent: CyberPalette.auroraCyan
            )
            .help("Compact keeps wing padding at 0 pt so dense menu bars like Blender stay unobstructed.")

            sliderRow(
                "Wing padding",
                value: Binding(
                    get: { workspace.notchWingPadding },
                    set: { workspace.setNotchWingPadding($0) }
                ),
                range: WorkspacePreferences.wingPaddingRange,
                unit: "pt"
            )
            sliderRow(
                "Max width",
                value: Binding(
                    get: { workspace.notchMaxWidth },
                    set: { workspace.setNotchMaxWidth($0) }
                ),
                range: WorkspacePreferences.maxWidthRange,
                unit: "pt"
            )
            sliderRow(
                "Capsule height",
                value: Binding(
                    get: { workspace.capsuleHeight },
                    set: { workspace.setCapsuleHeight($0) }
                ),
                range: WorkspacePreferences.capsuleHeightRange,
                unit: "pt"
            )
            sliderRow(
                "Corner radius",
                value: Binding(
                    get: { workspace.capsuleCornerRadius },
                    set: { workspace.setCapsuleCornerRadius($0) }
                ),
                range: WorkspacePreferences.cornerRadiusRange,
                unit: "pt"
            )
            sliderRow(
                "Floating top inset",
                value: Binding(
                    get: { workspace.floatingTopInset },
                    set: { workspace.setFloatingTopInset($0) }
                ),
                range: WorkspacePreferences.floatingTopInsetRange,
                unit: "pt"
            )
            HStack {
                Toggle("Hide hardware notch with black bar", isOn: Binding(
                    get: { workspace.hideNotchEnabled },
                    set: { workspace.setHideNotchEnabled($0) }
                ))
                .toggleStyle(.switch)
                Spacer()
                CyberPillButton("Reset to Detected", icon: "arrow.counterclockwise", accent: CyberPalette.auroraCyan, style: .glass) {
                    workspace.resetNotchGeometry(for: activeDisplay?.id)
                }
            }
        }

        CyberGlassCard(title: "Expanded Panel Size", icon: "arrow.up.left.and.arrow.down.right", accent: CyberPalette.auroraViolet, interactiveTilt: false) {
            sliderRow(
                "Panel width",
                value: Binding(
                    get: { workspace.panelWidth },
                    set: { workspace.setPanelWidth($0) }
                ),
                range: WorkspacePreferences.panelWidthRange,
                unit: "pt"
            )
            sliderRow(
                "Panel min height",
                value: Binding(
                    get: { workspace.panelHeight },
                    set: { workspace.setPanelHeight($0) }
                ),
                range: WorkspacePreferences.panelHeightRange,
                unit: "pt"
            )
            HStack {
                Spacer()
                CyberPillButton("Reset Panel Size", icon: "arrow.counterclockwise", accent: CyberPalette.auroraViolet, style: .glass) {
                    workspace.resetPanelSize()
                }
            }
        }

        CyberGlassCard(title: "Liquid-Glow Reveal", icon: "drop.fill", accent: CyberPalette.auroraPink, badge: "ZERO BLUR", interactiveTilt: false) {
            CyberToggleRow(
                icon: "sparkles",
                title: "Enable liquid-glow reveal on open",
                subtitle: "Zero-blur vector contour flow, drop, and ripple animation.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { workspace.liquidRevealEnabled },
                    set: { workspace.setLiquidRevealEnabled($0) }
                )
            )
            CyberSegmentedPicker(
                selection: Binding(
                    get: { workspace.liquidGlowStyle },
                    set: { workspace.setLiquidGlowStyle($0) }
                ),
                options: LiquidGlowStyle.allCases.map { ($0, $0.title) },
                accent: CyberPalette.auroraPink
            )
            HStack {
                Spacer()
                CyberPillButton("Preview Splash", icon: "sparkles", accent: CyberPalette.auroraCyan, style: .primary) {
                    model.onPreviewLiquidReveal?()
                }
            }
        }

        NotchWaveAndAlertsCard(workspace: workspace)
    }

    private func manualMetricStepper(
        label: String,
        isAuto: Bool,
        value: Int,
        range: ClosedRange<Int>,
        onChange: @escaping @MainActor @Sendable (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label).font(.system(size: 11.5, weight: .medium))
                if isAuto {
                    Text("(Auto)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Stepper(
                value: Binding(get: { value }, set: { newValue in onChange(newValue) }),
                in: range
            ) {
                Text("\(value) pt")
                    .font(.system(size: 12, design: .monospaced))
            }
        }
    }

    private func sliderRow(
        _ label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        unit: String
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .frame(width: 128, alignment: .leading)
            Slider(value: value, in: range)
            Text("\(Int(value.wrappedValue.rounded())) \(unit)")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
    }
}
