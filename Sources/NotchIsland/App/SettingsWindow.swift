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

        var badgeColors: [Color] {
            switch self {
            case .welcome: return [Color(red: 0.14, green: 0.78, blue: 0.90), Color(red: 0.34, green: 0.42, blue: 0.95)]
            case .actions: return [Color(red: 0.18, green: 0.56, blue: 0.98), Color(red: 0.08, green: 0.36, blue: 0.85)]
            case .general: return [Color(red: 0.50, green: 0.54, blue: 0.60), Color(red: 0.30, green: 0.33, blue: 0.38)]
            case .notch: return [Color(red: 0.10, green: 0.76, blue: 0.72), Color(red: 0.05, green: 0.52, blue: 0.62)]
            case .modules: return [Color(red: 0.98, green: 0.60, blue: 0.16), Color(red: 0.92, green: 0.38, blue: 0.10)]
            case .utilities: return [Color(red: 0.92, green: 0.32, blue: 0.66), Color(red: 0.58, green: 0.28, blue: 0.92)]
            case .controls: return [Color(red: 0.42, green: 0.44, blue: 0.96), Color(red: 0.28, green: 0.26, blue: 0.80)]
            case .powerAudio: return [Color(red: 0.22, green: 0.80, blue: 0.44), Color(red: 0.08, green: 0.60, blue: 0.34)]
            case .about: return [Color(red: 0.34, green: 0.54, blue: 0.76), Color(red: 0.22, green: 0.34, blue: 0.50)]
            }
        }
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
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 580),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = "Dynamic Pill"
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .visible
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 640, height: 460)
        panel.backgroundColor = NSColor(white: 0.08, alpha: 1)

        let root = SettingsRootView(model: model, state: state)
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: root)
        panel.contentView = host
        panel.setContentSize(NSSize(width: 760, height: 580))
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
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var audioOutputs: AudioOutputSwitcher
    @ObservedObject var peripherals: PeripheralBatteryMonitor
    @ObservedObject var battery: BatteryMonitor

    init(model: ActivityModel, state: SettingsWindowState) {
        self.model = model
        self.state = state
        self.workspace = model.workspace
        self.receipts = model.receipts
        self.updater = model.updater
        self.keepAwake = model.keepAwake
        self.audioOutputs = model.audioOutputs
        self.peripherals = model.peripherals
        self.battery = model.battery
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 180)
                .background(Color.black.opacity(0.28))

            Divider()
                .overlay(.white.opacity(0.08))

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        SettingsPaneBadge(pane: state.selectedPane, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.selectedPane.title)
                                .font(.system(size: 20, weight: .bold))
                            Text(state.selectedPane.subtitle)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.60))
                        }
                    }
                    .padding(.bottom, 2)

                    switch state.selectedPane {
                    case .welcome:
                        SettingsWelcomePane(
                            model: model,
                            workspace: workspace,
                            receipts: receipts,
                            media: model.media,
                            onGetStarted: {
                                UserDefaults.standard.set(true, forKey: "welcomeCompleted")
                                state.selectedPane = .notch
                            }
                        )
                    case .actions:
                        SettingsActionsPane(
                            model: model,
                            onSelectPane: { state.selectedPane = $0 }
                        )
                    case .general:
                        SettingsGeneralPane(
                            model: model,
                            workspace: workspace,
                            receipts: receipts,
                            onOpenWelcome: { state.selectedPane = .welcome }
                        )
                    case .notch:
                        SettingsNotchPane(model: model, workspace: workspace)
                    case .modules:
                        SettingsModulesPane(model: model, workspace: workspace)
                    case .utilities:
                        SettingsUtilitiesPane(
                            model: model,
                            m3: model.m3,
                            meetingKit: model.meetingKit,
                            snippets: model.snippets
                        )
                    case .controls:
                        SettingsControlsPane(model: model, workspace: workspace)
                    case .powerAudio:
                        SettingsPowerAudioPane(
                            model: model,
                            workspace: workspace,
                            keepAwake: keepAwake,
                            audioOutputs: audioOutputs,
                            peripherals: peripherals,
                            battery: battery
                        )
                    case .about:
                        SettingsAboutPane(model: model, updater: updater)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.top, 28)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.09, blue: 0.12),
                    Color(red: 0.06, green: 0.07, blue: 0.09)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .frame(minWidth: 620, minHeight: 440)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsWindow.Pane.allCases) { pane in
                SettingsSidebarRow(
                    pane: pane,
                    isSelected: state.selectedPane == pane,
                    onSelect: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            state.selectedPane = pane
                        }
                    }
                )
            }
            Spacer()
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

private struct SettingsCard<Content: View>: View {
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

private struct SettingsWelcomePane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var media: MediaRemoteController
    let onGetStarted: () -> Void

    @AppStorage("allowMusicAutomation") private var allowMusic = false
    @AppStorage("allowPlaybackAnalysis") private var allowAudioAnalysis = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
    }

    private var detectedSummary: String {
        let displays = DisplayResolver.connectedDisplays()
        guard let display = DisplayResolver.resolve(
            displays: displays,
            selection: workspace.displaySelection,
            preferredID: workspace.preferredDisplayID
        ).first ?? displays.first else {
            return HardwareModelDetector.modelIdentifier()
        }
        return DeviceDisplayProfile.resolveMetrics(
            for: display,
            mode: workspace.deviceProfilePreset,
            override: workspace.override(for: display.id),
            defaultWingPadding: workspace.notchWingPadding,
            defaultMaxWidth: workspace.notchMaxWidth,
            defaultCapsuleHeight: workspace.capsuleHeight,
            defaultCornerRadius: workspace.capsuleCornerRadius,
            defaultFloatingTopInset: workspace.floatingTopInset
        ).summary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Animated hero card
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                       let icon = NSImage(contentsOf: url) {
                        Image(nsImage: icon).resizable().frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "waveform.circle.fill")
                            .font(.system(size: 26))
                            .foregroundStyle(.cyan)
                    }
                    Divider().frame(height: 16)
                    Image(systemName: "waveform").foregroundStyle(.mint)
                    Divider().frame(height: 16)
                    Image(systemName: "timer").foregroundStyle(.orange)
                    Divider().frame(height: 16)
                    Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(.cyan)
                }
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(.black.opacity(0.86), in: Capsule())
                .overlay(Capsule().strokeBorder(.cyan.opacity(0.38), lineWidth: 1))
                .shadow(color: .cyan.opacity(0.28), radius: 20)
                .scaleEffect(appeared || reduceMotion ? 1.0 : 0.90)

                HStack(spacing: 8) {
                    Text("Dynamic Pill")
                        .font(.system(size: 24, weight: .bold))
                    Text("v\(appVersion)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.mint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.mint.opacity(0.14), in: Capsule())
                }

                Text(detectedSummary)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.06), in: Capsule())
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(
                RadialGradient(
                    colors: [
                        Color(red: 0.06, green: 0.25, blue: 0.34).opacity(0.9),
                        Color(red: 0.07, green: 0.08, blue: 0.12).opacity(0.95)
                    ],
                    center: .top,
                    startRadius: 10,
                    endRadius: 280
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.8)
            )

            // 2-card Presentation Mode selector
            VStack(alignment: .leading, spacing: 8) {
                Text("Presentation Mode")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.68))

                HStack(spacing: 12) {
                    modeCard(
                        mode: .notch,
                        symbol: "rectangle.topthird.inset.filled",
                        subtitle: "Lives flush in the Mac notch (or floats top-center on flat displays)."
                    )
                    modeCard(
                        mode: .menuBar,
                        symbol: "menubar.rectangle",
                        subtitle: "Compact live pill tucked cleanly into your macOS menu bar."
                    )
                }
            }

            // Permissions & Quick Setup
            SettingsCard("Permissions & Quick Setup") {
                setupRow(
                    symbol: "music.note",
                    tint: .pink,
                    title: "Apple Music",
                    detail: allowMusic && media.musicAccessDenied
                        ? "Allow Music in Privacy & Security → Automation."
                        : "Show artwork and control playback when Music is playing."
                ) {
                    if allowMusic && media.musicAccessDenied {
                        Button("Settings") { media.openAutomationSettings() }
                            .controlSize(.small)
                    }
                    Toggle("Apple Music", isOn: $allowMusic)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: allowMusic) { _, enabled in
                            media.automationChanged(enabled: enabled)
                        }
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "play.circle.fill",
                    tint: .green,
                    title: "Spotify",
                    detail: "Allow Automation to read tracks, artwork, and playback controls."
                ) {
                    Button("Connect") {
                        model.media.connect(PlaybackDeck.spotify)
                    }
                    .controlSize(.small)
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "safari",
                    tint: .blue,
                    title: "Safari Playback",
                    detail: safariStatusText
                ) {
                    if media.safariStatus == -1743 {
                        Button("Settings") { media.openAutomationSettings() }
                            .controlSize(.small)
                    }
                    Button(media.requestingSafari ? "Waiting…" : (media.safariStatus == nil ? "Request" : "Check")) {
                        media.requestSafariAccess()
                    }
                    .controlSize(.small)
                    .disabled(media.requestingSafari)
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "waveform",
                    tint: .mint,
                    title: "Audio-Reactive Bars on Hover",
                    detail: "Live FFT frequency visualization while hovering over the pill."
                ) {
                    Toggle("Audio-reactive bars", isOn: $allowAudioAnalysis)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "tray.and.arrow.down.fill",
                    tint: .cyan,
                    title: "Incoming AirDrops (Downloads)",
                    detail: receipts.unavailable
                        ? "Allow Downloads access in Privacy & Security → Files & Folders."
                        : "Checks transfer metadata on new files arriving in Downloads."
                ) {
                    if receipts.unavailable {
                        Button("Allow…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                    Toggle("Incoming AirDrops", isOn: Binding(
                        get: { receipts.enabled },
                        set: { receipts.setEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }

                Divider().overlay(.white.opacity(0.06))

                setupRow(
                    symbol: "sparkles",
                    tint: .cyan,
                    title: "Liquid-Glow Reveal",
                    detail: "Preview the zero-blur contour flow, drop, and ripple animation."
                ) {
                    Button("Preview Liquid Splash") {
                        model.onPreviewLiquidReveal?()
                    }
                    .controlSize(.small)
                }
            }

            HStack {
                Text("Closing this window keeps Dynamic Pill running in the notch or menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onGetStarted) {
                    HStack(spacing: 6) {
                        Text("Get Started →")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .foregroundStyle(.black)
                    .background(.mint.gradient, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.48, dampingFraction: 0.78)) {
                appeared = true
            }
        }
    }

    private var safariStatusText: String {
        switch media.safariStatus {
        case 0: return "Automation allowed. Enable JavaScript from Apple Events in Safari."
        case -1743: return "macOS denied Safari access. Open Automation settings to enable."
        case -600: return "Open Safari, then click Check."
        case nil: return "Control active video tabs in Safari with one click."
        case let status?: return "Access check returned \(status). Reopen Safari and retry."
        }
    }

    private func modeCard(mode: PresentationMode, symbol: String, subtitle: String) -> some View {
        let selected = workspace.presentationMode == mode
        return Button {
            workspace.setPresentationMode(mode)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(selected ? .mint : .white.opacity(0.72))
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.mint)
                    }
                }
                Text(mode.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Color.mint.opacity(0.11) : Color.white.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Color.mint.opacity(0.65) : Color.white.opacity(0.09), lineWidth: selected ? 1.2 : 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func setupRow<Control: View>(
        symbol: String,
        tint: Color,
        title: String,
        detail: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            control()
        }
    }
}

private struct SettingsGeneralPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var receipts: AirDropReceipts
    let onOpenWelcome: () -> Void

    var body: some View {
        SettingsCard("Presentation") {
            Picker("Mode", selection: Binding(
                get: { workspace.presentationMode },
                set: { workspace.setPresentationMode($0) }
            )) {
                ForEach(PresentationMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            Picker("Compact layout", selection: Binding(
                get: { workspace.compactLayout },
                set: { workspace.setCompactLayout($0) }
            )) {
                ForEach(CompactLayoutMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            Picker("Activity ordering", selection: Binding(
                get: { workspace.orderMode },
                set: { workspace.setOrderMode($0) }
            )) {
                ForEach(ActivityOrderMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
        }

        SettingsCard("Displays & Behavior") {
            let displays = DisplayResolver.connectedDisplays()
            Picker("Show on", selection: Binding(
                get: { workspace.displaySelection },
                set: { workspace.setDisplaySelection($0) }
            )) {
                ForEach(DisplaySelectionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if workspace.displaySelection == .specific && !displays.isEmpty {
                Picker("Target display", selection: Binding(
                    get: { workspace.preferredDisplayID ?? displays[0].id },
                    set: { workspace.setPreferredDisplayID($0) }
                )) {
                    ForEach(displays) { display in
                        Text(display.name).tag(display.id)
                    }
                }
            }
            Toggle("Hide in fullscreen apps", isOn: Binding(
                get: { workspace.hideInFullscreen },
                set: { workspace.setHideInFullscreen($0) }
            ))
            Toggle("Icons only in compact pill", isOn: Binding(
                get: { model.compact.iconsOnly },
                set: { model.setIconsOnly($0) }
            ))
            Divider().overlay(.white.opacity(0.08))
            Toggle("Show Dynamic Pill in Dock", isOn: Binding(
                get: { workspace.showInDock },
                set: { workspace.setShowInDock($0) }
            ))
            Text("Off by default so Dynamic Pill stays cleanly in the notch. Use the Power button in the notch header to Quit.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        SettingsCard("AirDrop & Permissions") {
            Toggle("Show incoming AirDrops", isOn: Binding(
                get: { receipts.enabled },
                set: { receipts.setEnabled($0) }
            ))
            if receipts.unavailable {
                Button("Allow Downloads access…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.link)
            } else {
                Text("Checks transfer metadata on new files in Downloads.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Divider().overlay(.white.opacity(0.08))
            Button("Welcome & Permissions…") {
                onOpenWelcome()
            }
        }
        .toggleStyle(.switch)
    }
}

private struct SettingsNotchPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences

    var body: some View {
        let displays = DisplayResolver.connectedDisplays()
        let activeDisplay = DisplayResolver.resolve(
            displays: displays,
            selection: workspace.displaySelection,
            preferredID: workspace.preferredDisplayID
        ).first ?? displays.first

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

            SettingsCard("Detected Hardware") {
                Label(metrics.summary, systemImage: "display")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.mint)
                Picker("Device profile", selection: Binding(
                    get: { workspace.deviceProfilePreset },
                    set: { workspace.setDeviceProfilePreset($0) }
                )) {
                    ForEach(DeviceProfilePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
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

        SettingsCard("Capsule Size & Shape") {
            Picker("Size preset", selection: Binding(
                get: { workspace.notchSizePreset },
                set: { workspace.applyNotchSizePreset($0) }
            )) {
                ForEach(NotchSizePreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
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
                Spacer()
                Button("Reset to Detected") {
                    workspace.resetNotchGeometry(for: activeDisplay?.id)
                }
            }
        }
        .toggleStyle(.switch)

        SettingsCard("Expanded Panel Size") {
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
                Button("Reset Panel Size") {
                    workspace.resetPanelSize()
                }
            }
        }

        SettingsCard("Liquid-Glow Reveal") {
            Toggle("Enable liquid-glow reveal on open", isOn: Binding(
                get: { workspace.liquidRevealEnabled },
                set: { workspace.setLiquidRevealEnabled($0) }
            ))
            Picker("Glow style", selection: Binding(
                get: { workspace.liquidGlowStyle },
                set: { workspace.setLiquidGlowStyle($0) }
            )) {
                ForEach(LiquidGlowStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Text("Zero-blur vector glow animation when opening from rest.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Preview Splash") {
                    model.onPreviewLiquidReveal?()
                }
            }
            Divider().overlay(.white.opacity(0.08))
            Toggle("Under-Notch Beat Waveform", isOn: Binding(
                get: { workspace.underNotchWaveformEnabled },
                set: { workspace.setUnderNotchWaveformEnabled($0) }
            ))
            Text("Compact Apple-style reactive wave centered below the camera while music plays.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .toggleStyle(.switch)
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
                value: Binding(get: { value }, set: onChange),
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

private struct SettingsModulesPane: View {
    @AppStorage("allowPlaybackAnalysis") private var analyzePlayback = false
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences

    var body: some View {
        let inPriority = workspace.orderMode == .automaticPriority
        let order = inPriority ? workspace.automaticPriorityOrder : workspace.fixedOrder

        SettingsCard(inPriority ? "Priority Order & Modules" : "Module Order & Visibility") {
            ForEach(Array(order.enumerated()), id: \.element) { index, id in
                let enabled = workspace.isEnabled(id)
                let always = workspace.alwaysShow(id)
                HStack(spacing: 10) {
                    Image(systemName: id.symbol)
                        .foregroundStyle(enabled ? .mint : .secondary)
                        .frame(width: 18)
                    Text(id.title)
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if id.hasExpandedTab && enabled {
                        let detached = workspace.isDetached(id)
                        Button(detached ? "Re-attach" : "Detach") {
                            workspace.toggleDetached(id)
                        }
                        .controlSize(.small)
                    }
                    Button(always ? "Pinned" : "Auto") {
                        workspace.setAlwaysShow(!always, for: id)
                    }
                    .controlSize(.small)
                    .disabled(!enabled)
                    Button {
                        workspace.moveModule(id, offset: -1, inPriorityOrder: inPriority)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                    Button {
                        workspace.moveModule(id, offset: 1, inPriorityOrder: inPriority)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .disabled(index == order.count - 1)
                    Toggle(id.title, isOn: Binding(
                        get: { enabled },
                        set: { workspace.setEnabled($0, for: id) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                if index < order.count - 1 {
                    Divider().overlay(.white.opacity(0.06))
                }
            }
        }

        SettingsCard("Music & Lyrics") {
            Toggle("Synchronized lyrics button", isOn: Binding(
                get: { model.lyricsEnabled },
                set: { model.setLyricsEnabled($0) }
            ))
            Toggle("Audio-reactive bars on hover", isOn: $analyzePlayback)
            Text("Away from the pill, bars animate using playback timing without audio capture.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .toggleStyle(.switch)
    }
}

private struct SettingsControlsPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @AppStorage(GesturePreferences.tracksKey) private var tracks = true
    @AppStorage(GesturePreferences.volumeKey) private var volume = true
    @AppStorage(GesturePreferences.reverseTracksKey) private var reverseTracks = false
    @AppStorage(GesturePreferences.reverseVolumeKey) private var reverseVolume = false

    var body: some View {
        SettingsCard("Shortcuts & Knock") {
            HStack {
                Text("Command palette")
                Spacer()
                Text(workspace.commandPaletteShortcut.displayString)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            Picker("Double-tap modifier (Knock)", selection: Binding(
                get: { workspace.knockModifier },
                set: { workspace.setKnockModifier($0) }
            )) {
                ForEach(KnockModifier.allCases) { mod in
                    Text(mod == .off ? "Off" : "\(mod.symbol) \(mod.title)").tag(mod)
                }
            }
        }

        SettingsCard("HUD & Indicators") {
            Picker("Alternate HUD style", selection: Binding(
                get: { workspace.altHUDStyle },
                set: { workspace.setAltHUDStyle($0) }
            )) {
                ForEach(AltHUDStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            Toggle("Show Caps Lock HUD", isOn: Binding(
                get: { workspace.capsLockHUDEnabled },
                set: { workspace.setCapsLockHUDEnabled($0) }
            ))
        }
        .toggleStyle(.switch)

        SettingsCard("Two-Finger Swipes") {
            Toggle("Enable track swipes", isOn: $tracks)
            Toggle("Invert track swipes", isOn: $reverseTracks)
                .disabled(!tracks)
            Divider().overlay(.white.opacity(0.06))
            Toggle("Enable volume swipes", isOn: $volume)
            Toggle("Invert volume swipes", isOn: $reverseVolume)
                .disabled(!volume)
        }
        .toggleStyle(.switch)

        SettingsCard("Connect Media Player") {
            Menu("Connect player…") {
                ForEach(model.media.connectablePlayers, id: \.self) { id in
                    Button(model.media.playerName(id)) {
                        model.media.connect(id)
                    }
                }
            }
            Text("Browser controls use the selected tab and require JavaScript from Apple Events.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SettingsPowerAudioPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var audioOutputs: AudioOutputSwitcher
    @ObservedObject var peripherals: PeripheralBatteryMonitor
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        SettingsCard("Power & Keep Awake") {
            Toggle("Keep display awake", isOn: Binding(
                get: { keepAwake.isActive },
                set: { keepAwake.setEnabled($0) }
            ))
            Toggle("Always show battery % when idle", isOn: Binding(
                get: { model.alwaysShowBattery },
                set: { model.setIdleBattery($0) }
            ))
            HStack(spacing: 12) {
                Text("Full charge alert threshold")
                    .frame(width: 170, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(workspace.fullChargeThreshold) },
                        set: { workspace.setFullChargeThreshold(Int($0.rounded())) }
                    ),
                    in: Double(WorkspacePreferences.fullChargeThresholdRange.lowerBound)...Double(WorkspacePreferences.fullChargeThresholdRange.upperBound),
                    step: 1
                )
                Text("\(workspace.fullChargeThreshold)%")
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(width: 42, alignment: .trailing)
            }
            Toggle("Play sound on low battery", isOn: Binding(
                get: { workspace.lowBatterySoundEnabled },
                set: { workspace.setLowBatterySoundEnabled($0) }
            ))
            if battery.hasBattery {
                Button("Open macOS Battery Settings…") {
                    battery.openBatterySettings()
                }
                .buttonStyle(.link)
            }
        }
        .toggleStyle(.switch)

        SettingsCard("Audio Output") {
            if audioOutputs.devices.isEmpty {
                Text("No output devices reported.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(audioOutputs.devices) { device in
                    Button {
                        _ = audioOutputs.select(device)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: device.symbol)
                                .frame(width: 18)
                                .foregroundStyle(device.isDefault ? .mint : .secondary)
                            Text(device.name)
                            Spacer()
                            if device.isDefault {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.mint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        SettingsCard("Peripheral Batteries") {
            HStack(spacing: 12) {
                Text("Low battery alert threshold")
                    .frame(width: 170, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { Double(workspace.lowPeripheralBatteryThreshold) },
                        set: { workspace.setLowPeripheralBatteryThreshold(Int($0.rounded())) }
                    ),
                    in: Double(WorkspacePreferences.lowPeripheralBatteryThresholdRange.lowerBound)...Double(WorkspacePreferences.lowPeripheralBatteryThresholdRange.upperBound),
                    step: 1
                )
                Text("\(workspace.lowPeripheralBatteryThreshold)%")
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(width: 42, alignment: .trailing)
            }
            if peripherals.peripherals.isEmpty {
                Text("No Apple wireless peripherals detected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Divider().overlay(.white.opacity(0.06))
                ForEach(peripherals.peripherals) { device in
                    HStack {
                        Image(systemName: device.kind.symbol)
                            .frame(width: 18)
                        Text(device.name)
                        Spacer()
                        Text("\(device.percentage)%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(device.percentage <= workspace.lowPeripheralBatteryThreshold ? .orange : .secondary)
                    }
                }
            }
        }
    }
}

private struct SettingsUtilitiesPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var m3: WorkspaceM3Settings
    @ObservedObject var meetingKit: MeetingSurvivalController
    @ObservedObject var snippets: SnippetsAndLauncherStore

    @State private var newTitle = ""
    @State private var newTrigger = ""
    @State private var newBody = ""

    var body: some View {
        SettingsCard("Shelf, Capture & Alerts") {
            Toggle("Clipboard History + Vision OCR (memory only)", isOn: Binding(
                get: { m3.clipboardHistoryEnabled },
                set: { m3.setClipboardHistoryEnabled($0) }
            ))
            Toggle("Screenshot Auto-Stage", isOn: Binding(
                get: { m3.screenshotAutoStageEnabled },
                set: { m3.setScreenshotAutoStageEnabled($0) }
            ))
            Toggle("Download Finished Alerts", isOn: Binding(
                get: { m3.downloadAlertsEnabled },
                set: { m3.setDownloadAlertsEnabled($0) }
            ))
            Toggle("USB / DMG Mount Alerts", isOn: Binding(
                get: { m3.usbMountAlertsEnabled },
                set: { m3.setUSBMountAlertsEnabled($0) }
            ))
            Toggle("Meeting Kit (Camera/Mic dot & Mute, 0 purple dot)", isOn: Binding(
                get: { m3.meetingKitEnabled },
                set: { m3.setMeetingKitEnabled($0) }
            ))
        }
        .toggleStyle(.switch)

        SettingsCard("Quick Tools") {
            HStack(spacing: 10) {
                Button {
                    model.pickColor()
                } label: {
                    Label("Pick Color (#HEX)", systemImage: "eyedropper")
                }

                Button {
                    _ = meetingKit.toggleMicMute()
                } label: {
                    Label(
                        meetingKit.isMicMuted ? "Unmute Microphones" : "Mute All Microphones",
                        systemImage: meetingKit.isMicMuted ? "mic.fill" : "mic.slash.fill"
                    )
                }
            }
        }

        SettingsCard("Text Snippets") {
            if snippets.snippets.isEmpty {
                Text("No snippets saved yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snippets.snippets) { snippet in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(snippet.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                if !snippet.trigger.isEmpty {
                                    Text(snippet.trigger)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }
                            Text(snippet.body)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Button("Paste") {
                            _ = snippets.pasteSnippet(snippet)
                        }
                        .controlSize(.small)
                        Button {
                            snippets.removeSnippet(id: snippet.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Delete \(snippet.title)")
                    }
                }
            }

            Divider().overlay(.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Title", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                    TextField("Trigger (e.g. /sig)", text: $newTrigger)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 160)
                }
                TextField("Snippet text…", text: $newBody)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Add Snippet") {
                        guard snippets.addSnippet(title: newTitle, trigger: newTrigger, body: newBody) != nil else { return }
                        newTitle = ""
                        newTrigger = ""
                        newBody = ""
                    }
                    .controlSize(.small)
                    .disabled(
                        newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || newBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }

        SettingsCard("Pinned Apps") {
            if snippets.pinnedApps.isEmpty {
                Text("Pin favorite apps for quick launch from the Command Palette (⌃⌥K).")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(snippets.pinnedApps) { app in
                    HStack(spacing: 10) {
                        Image(systemName: "app.fill")
                            .foregroundStyle(.mint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(app.name)
                                .font(.system(size: 12.5, weight: .medium))
                            Text(app.bundleID.isEmpty ? app.path : app.bundleID)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Button("Open") {
                            snippets.openApp(app)
                        }
                        .controlSize(.small)
                        Button("Remove") {
                            snippets.removeApp(id: app.id)
                        }
                        .controlSize(.small)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Add App…") {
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
}

private struct SettingsActionsPane: View {
    @ObservedObject var model: ActivityModel
    let onSelectPane: (SettingsWindow.Pane) -> Void
    @State private var query = ""

    private var actions: [WorkspaceAction] {
        let callbacks = WorkspaceActionRegistry.HostCallbacks(
            openPanel: { model.onOpenCommandPalette?() },
            openTab: { tab in
                model.selectTab(tab)
            },
            openSettings: { onSelectPane(.general) },
            openBattery: { onSelectPane(.powerAudio) }
        )
        let all = WorkspaceActionRegistry.actions(for: model, host: callbacks)
        return WorkspaceActionRegistry.filter(actions: all, query: query)
    }

    var body: some View {
        SettingsCard {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search actions, tools, snippets, pinned apps…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Text("Every Dynamic Pill action is clickable here — shortcut \(model.workspace.commandPaletteShortcut.displayString) is purely optional.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        SettingsCard("Available Actions (\(actions.count))") {
            if actions.isEmpty {
                Text("No matching actions.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(actions) { action in
                    SettingsActionRow(action: action)
                }
            }
        }
    }
}

private struct SettingsActionRow: View {
    let action: WorkspaceAction
    @State private var isHovering = false

    var body: some View {
        Button {
            action.handler()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(action.isEnabled ? Color.mint : Color.secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(action.isEnabled ? Color.primary : Color.secondary)
                        .lineLimit(1)
                    if let detail = action.isEnabled ? action.subtitle : (action.disabledReason ?? action.subtitle) {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(action.isEnabled ? Color.secondary : Color.orange.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let module = action.moduleID {
                    Text(module.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.white.opacity(0.06), in: Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovering && action.isEnabled ? Color.white.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!action.isEnabled)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}

private struct SettingsAboutPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var updater: UpdateManager

    var body: some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev"
        SettingsCard("Dynamic Pill") {
            HStack {
                Text("Version")
                Spacer()
                Text(version)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Toggle("Check for updates automatically", isOn: Binding(
                get: { updater.autoCheckUpdates },
                set: { updater.setAutoCheckUpdates($0) }
            ))
            HStack {
                Button("Check for Updates…") {
                    updater.checkForUpdates(userInitiated: true)
                }
                Spacer()
                Button("Refresh Music") {
                    model.media.retryMusic()
                }
                Button("Quit Dynamic Pill") {
                    NSApp.terminate(nil)
                }
            }
        }
        .toggleStyle(.switch)
    }
}
