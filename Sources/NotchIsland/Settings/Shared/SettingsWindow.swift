import AppKit
import SwiftUI

@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()

    enum Pane: String, CaseIterable, Identifiable {
        case welcome
        case actions
        case general
        case notch
        case modules
        case utilities
        case controls
        case powerAudio
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .welcome: return "Welcome"
            case .actions: return "Quick Actions"
            case .general: return "General"
            case .notch: return "Notch & Liquid"
            case .modules: return "Modules"
            case .utilities: return "Utilities"
            case .controls: return "Controls"
            case .powerAudio: return "Power & Audio"
            case .about: return "About"
            }
        }

        var symbol: String {
            switch self {
            case .welcome: return "sparkles"
            case .actions: return "magnifyingglass"
            case .general: return "gearshape.fill"
            case .notch: return "rectangle.topthird.inset.filled"
            case .modules: return "square.grid.2x2.fill"
            case .utilities: return "wand.and.stars"
            case .controls: return "keyboard.fill"
            case .powerAudio: return "battery.100.bolt"
            case .about: return "info.circle.fill"
            }
        }

        var subtitle: String {
            switch self {
            case .welcome: return "Set up permissions, display layout, and discover Dynamic Pill."
            case .actions: return "Search and run every Dynamic Pill command without memorizing shortcuts."
            case .general: return "Choose where Dynamic Pill lives, how it orders items, and Dock behavior."
            case .notch: return "Calibrate notch geometry, wing padding, waveform glow, and splash reveal."
            case .modules: return "Enable, pin, reorder, or detach individual workspace modules."
            case .utilities: return "Clipboard OCR, screenshots, downloads, alerts, snippets, and pinned apps."
            case .controls: return "Configure shortcuts, Knock gesture, HUD styles, and trackpad swipes."
            case .powerAudio: return "Manage Keep Awake, audio outputs, battery alerts, and peripherals."
            case .about: return "Version details, software updates, and app lifecycle controls."
            }
        }

        var primaryAccent: Color {
            switch self {
            case .welcome: return CyberPalette.auroraCyan
            case .actions: return CyberPalette.neonSky
            case .general: return Color(red: 0.62, green: 0.68, blue: 0.78)
            case .notch: return CyberPalette.auroraCyan
            case .modules: return CyberPalette.neonAmber
            case .utilities: return CyberPalette.auroraPink
            case .controls: return CyberPalette.auroraViolet
            case .powerAudio: return CyberPalette.neonMint
            case .about: return CyberPalette.neonSky
            }
        }

        var secondaryAccent: Color {
            switch self {
            case .welcome: return CyberPalette.auroraViolet
            case .actions: return CyberPalette.auroraViolet
            case .general: return Color(red: 0.36, green: 0.42, blue: 0.56)
            case .notch: return CyberPalette.auroraViolet
            case .modules: return CyberPalette.neonCoral
            case .utilities: return CyberPalette.auroraViolet
            case .controls: return CyberPalette.auroraPink
            case .powerAudio: return CyberPalette.auroraCyan
            case .about: return Color(red: 0.32, green: 0.44, blue: 0.66)
            }
        }

        var badgeColors: [Color] { [primaryAccent, secondaryAccent] }
    }

    private var window: NSWindow?
    private let state = SettingsWindowState()

    private init() {}

    func show(_ model: ActivityModel, initialPane: Pane = .general) {
        state.selectedPane = initialPane
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Dynamic Pill"
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .visible
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 680, height: 500)
        panel.backgroundColor = NSColor(red: 0.03, green: 0.03, blue: 0.06, alpha: 1)

        let root = SettingsRootView(model: model, state: state)
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: root)
        panel.contentView = host
        panel.setContentSize(NSSize(width: 820, height: 620))
        panel.center()
        window = panel

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }
}

@MainActor
private final class SettingsWindowState: ObservableObject {
    @Published var selectedPane: SettingsWindow.Pane = .general
}

private struct SettingsRootView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var state: SettingsWindowState
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var updater: UpdateManager
    @ObservedObject var settingsTheme: SettingsThemeStore
    @ObservedObject var localization: LocalizationSettings

    init(model: ActivityModel, state: SettingsWindowState) {
        self.model = model
        self.state = state
        self.workspace = model.workspace
        self.receipts = model.receipts
        self.updater = model.updater
        self.settingsTheme = model.settingsTheme
        self.localization = model.localization
    }

    var body: some View {
        ZStack {
            CyberAuroraBackdrop()
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Opaque translucent titlebar guard strip so scrolled content never bleeds behind the title.
                Color.black.opacity(0.42)
                    .frame(height: 38)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(Color.white.opacity(0.06))
                            .frame(height: 1)
                    }

                HStack(spacing: 0) {
                    sidebar
                        .frame(width: 196)
                        .background(Color.black.opacity(0.32))

                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 1)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            switch state.selectedPane {
                            case .welcome:
                                SettingsWelcomePane(
                                    model: model,
                                    workspace: workspace,
                                    receipts: receipts,
                                    media: model.media,
                                    onSelectPane: { state.selectedPane = $0 },
                                    onGetStarted: {
                                        UserDefaults.standard.set(true, forKey: "welcomeCompleted")
                                        state.selectedPane = .notch
                                    }
                                )
                            case .actions:
                                SettingsActionsPane(model: model)
                            case .general:
                                SettingsGeneralPane(
                                    model: model,
                                    workspace: workspace,
                                    receipts: receipts,
                                    settingsTheme: settingsTheme,
                                    localization: localization,
                                    onOpenWelcome: { state.selectedPane = .welcome }
                                )
                            case .notch:
                                SettingsNotchPane(model: model, workspace: workspace)
                            case .modules:
                                SettingsModulesPane(model: model, workspace: workspace)
                            case .utilities:
                                SettingsUtilitiesPane(model: model)
                            case .controls:
                                SettingsControlsPane(model: model, workspace: workspace)
                            case .powerAudio:
                                SettingsPowerAudioPane(model: model, workspace: workspace)
                            case .about:
                                SettingsAboutPane(model: model, updater: updater)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.top, 20)
                        .padding(.bottom, 28)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(minWidth: 680, minHeight: 500)
        .environment(\.settingsAppearance, settingsTheme.appearance)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [CyberPalette.auroraCyan, CyberPalette.auroraViolet],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "waveform")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 26, height: 26)
                Text("Dynamic Pill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 10)

            ForEach(SettingsWindow.Pane.allCases) { pane in
                CyberSidebarItem(
                    title: pane.title,
                    icon: pane.symbol,
                    accent: pane.primaryAccent,
                    secondary: pane.secondaryAccent,
                    isSelected: state.selectedPane == pane
                ) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        state.selectedPane = pane
                    }
                }
            }

            Spacer()

            CyberStatusChip(
                text: HardwareModelDetector.modelIdentifier(),
                color: CyberPalette.auroraCyan,
                icon: "cpu"
            )
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
        .padding(12)
    }
}

private struct SettingsPaneBadge: View {
    let pane: SettingsWindow.Pane
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(
                LinearGradient(
                    colors: pane.badgeColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(.white.opacity(0.24), lineWidth: 0.6)
            )
            .overlay(
                Image(systemName: pane.symbol)
                    .font(.system(size: size * 0.50, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}

private struct SettingsSidebarRow: View {
    let pane: SettingsWindow.Pane
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                SettingsPaneBadge(pane: pane, size: 22)
                    .scaleEffect(isHovering && !isSelected ? 1.06 : 1.0)
                Text(pane.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : (isHovering ? .white.opacity(0.95) : .white.opacity(0.76)))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.14) : (isHovering ? Color.white.opacity(0.06) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? Color.white.opacity(0.12) : Color.clear, lineWidth: 0.6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
    }
}

struct SettingsCard<Content: View>: View {
    let title: String?
    let icon: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String? = nil, icon: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let title {
                HStack(spacing: 6) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                }
            }
            content()
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.white.opacity(0.052),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.14), .white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.7
                )
        )
    }
}
