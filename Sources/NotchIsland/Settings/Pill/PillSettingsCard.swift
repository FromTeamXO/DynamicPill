import SwiftUI

/// Dedicated Menu-Bar Pill UI settings kept strictly separate from Notch Overlay settings.
/// Owns compact status-item pill appearance (`iconsOnly`) and two-finger trackpad swipes.
struct PillCompactAppearanceCard: View {
    @ObservedObject var model: ActivityModel

    var body: some View {
        CyberGlassCard(
            title: "Menu Bar Pill Appearance",
            subtitle: "Applies only to Menu Bar mode (separate from Notch Overlay).",
            icon: "menubar.rectangle",
            accent: CyberPalette.auroraViolet,
            badge: "PILL ONLY",
            interactiveTilt: false
        ) {
            CyberToggleRow(
                icon: "square.grid.3x3.fill",
                title: "Icons only in compact pill",
                subtitle: "Keep the resting menu-bar pill minimal without scrolling track titles.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { model.compact.iconsOnly },
                    set: { model.setIconsOnly($0) }
                )
            )
        }
    }
}

/// Dedicated Menu-Bar Pill two-finger swipe settings (`GesturePreferences`).
struct PillSwipeSettingsCard: View {
    @AppStorage(GesturePreferences.tracksKey) private var tracks = true
    @AppStorage(GesturePreferences.volumeKey) private var volume = true
    @AppStorage(GesturePreferences.reverseTracksKey) private var reverseTracks = false
    @AppStorage(GesturePreferences.reverseVolumeKey) private var reverseVolume = false

    var body: some View {
        CyberGlassCard(
            title: "Two-Finger Swipes",
            subtitle: "Scroll naturally on the Menu Bar Pill to skip tracks or adjust volume.",
            icon: "hand.draw.fill",
            accent: CyberPalette.neonMint,
            badge: "PILL ONLY"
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
    }
}
