import SwiftUI

/// Dedicated Notch Overlay settings card for under-notch wave and notch dropdown alerts.
/// Mirrors `Settings/Pill/PillSettingsCard.swift` so Notch-only and Pill-only UI controls
/// live in their own folders while remaining linked inside the shared `SettingsWindow`.
struct NotchWaveAndAlertsCard: View {
    @ObservedObject var workspace: WorkspacePreferences

    var body: some View {
        CyberGlassCard(
            title: "Notch Wave & Alerts",
            subtitle: "Applies only to Notch Overlay & Floating Capsule mode.",
            icon: "waveform.path.ecg",
            accent: CyberPalette.auroraPink,
            badge: "NOTCH ONLY",
            interactiveTilt: false
        ) {
            CyberToggleRow(
                icon: "waveform",
                title: "Under-Notch Silk Wave",
                subtitle: "Cover-colored reactive wave glowing below the camera while music plays. Zero purple dot.",
                accent: CyberPalette.auroraPink,
                isOn: Binding(
                    get: { workspace.underNotchWaveformEnabled },
                    set: { workspace.setUnderNotchWaveformEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "playpause.fill",
                title: "Play / Pause Notifications",
                subtitle: "Show an artwork card with media details when playback is played or paused (e.g., from AirPods or media keys).",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { workspace.playbackStateAlertsEnabled },
                    set: { workspace.setPlaybackStateAlertsEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "music.note",
                title: "Track-Change Notifications",
                subtitle: "Off by default. Drop an album-art card below the notch whenever a new song starts automatically.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { workspace.trackChangeAlertsEnabled },
                    set: { workspace.setTrackChangeAlertsEnabled($0) }
                )
            )
        }
    }
}
