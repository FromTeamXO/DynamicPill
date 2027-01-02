import AppKit
import SwiftUI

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
