import AppKit
import SwiftUI

struct SettingsGeneralPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var settingsTheme: SettingsThemeStore
    @ObservedObject var localization: LocalizationSettings
    let onOpenWelcome: () -> Void

    var body: some View {
        let languageOptions: [(value: String, label: String)] =
            [("system", localization.tr("System Default"))] +
            L10n.supportedLocales.map { ($0.code, $0.nativeName) }

        CyberHeroBanner(
            icon: "gearshape.fill",
            title: "General",
            subtitle: "Choose where Dynamic Pill lives, how it orders items, and Dock behavior.",
            accent: CyberPalette.neonSky,
            secondaryAccent: CyberPalette.auroraViolet
        )

        CyberGlassCard(title: "Presentation", icon: "rectangle.on.rectangle.angled", accent: CyberPalette.neonSky, interactiveTilt: false) {
            CyberMenuPicker(
                "Appearance",
                selection: Binding(
                    get: { settingsTheme.appearance },
                    set: { settingsTheme.setAppearance($0) }
                ),
                options: SettingsAppearance.allCases.map { ($0, $0.title) },
                accent: CyberPalette.neonSky,
                subtitle: "Obsidian Titanium matches the notch hardware; Cyber Aurora adds vibrant neon pools."
            )
            CyberMenuPicker(
                "Language",
                selection: Binding(
                    get: { localization.languageOverride },
                    set: { localization.setLanguageOverride($0) }
                ),
                options: languageOptions,
                accent: CyberPalette.auroraCyan,
                subtitle: "Applies across \(localization.tr("Tools")) and localized Dynamic Pill labels."
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberMenuPicker(
                "Mode",
                selection: Binding(
                    get: { workspace.presentationMode },
                    set: { workspace.setPresentationMode($0) }
                ),
                options: PresentationMode.allCases.map { ($0, $0.title) },
                accent: CyberPalette.neonSky
            )
            CyberMenuPicker(
                "Compact layout",
                selection: Binding(
                    get: { workspace.compactLayout },
                    set: { workspace.setCompactLayout($0) }
                ),
                options: CompactLayoutMode.allCases.map { ($0, $0.title) },
                accent: CyberPalette.auroraCyan
            )
            CyberMenuPicker(
                "Activity ordering",
                selection: Binding(
                    get: { workspace.orderMode },
                    set: { workspace.setOrderMode($0) }
                ),
                options: ActivityOrderMode.allCases.map { ($0, $0.title) },
                accent: CyberPalette.auroraViolet
            )
        }

        CyberGlassCard(title: "Displays & Behavior", icon: "display", accent: CyberPalette.auroraCyan, interactiveTilt: false) {
            let displays = DisplayResolver.connectedDisplays()
            CyberMenuPicker(
                "Show on",
                selection: Binding(
                    get: { workspace.displaySelection },
                    set: { workspace.setDisplaySelection($0) }
                ),
                options: DisplaySelectionMode.allCases.map { ($0, $0.title) },
                accent: CyberPalette.auroraCyan
            )
            if workspace.displaySelection == .specific && !displays.isEmpty {
                CyberMenuPicker(
                    "Target display",
                    selection: Binding(
                        get: { workspace.preferredDisplayID ?? displays[0].id },
                        set: { workspace.setPreferredDisplayID($0) }
                    ),
                    options: displays.map { ($0.id, $0.name) },
                    accent: CyberPalette.neonSky
                )
            }
            CyberToggleRow(
                icon: "arrow.up.left.and.arrow.down.right",
                title: "Hide in fullscreen apps",
                subtitle: "Automatically step aside when watching fullscreen video or gaming.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { workspace.hideInFullscreen },
                    set: { workspace.setHideInFullscreen($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "dock.rectangle",
                title: "Show Dynamic Pill in Dock",
                subtitle: "Off by default so Dynamic Pill stays cleanly in the notch. Use the Power button in the notch header to Quit.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { workspace.showInDock },
                    set: { workspace.setShowInDock($0) }
                )
            )
        }

        PillCompactAppearanceCard(model: model)

        CyberGlassCard(title: "AirDrop & Permissions", icon: "dot.radiowaves.left.and.right", accent: CyberPalette.neonMint, interactiveTilt: false) {
            CyberToggleRow(
                icon: "tray.and.arrow.down.fill",
                title: "Show incoming AirDrops",
                subtitle: "Checks transfer metadata on new files in Downloads.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { receipts.enabled },
                    set: { receipts.setEnabled($0) }
                )
            )
            if receipts.unavailable {
                CyberPillButton("Allow Downloads Access…", icon: "folder.badge.gearshape", accent: CyberPalette.neonAmber, style: .glass) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberPillButton("Open Welcome & Feature Guide", icon: "sparkles", accent: CyberPalette.auroraCyan, style: .primary) {
                onOpenWelcome()
            }
        }
    }
}
