import SwiftUI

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
