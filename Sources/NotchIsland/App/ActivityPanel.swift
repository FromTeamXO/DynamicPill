import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

private struct FrostedSurface: View {
    var tint: Color? = nil
    var cornerRadius: CGFloat = 28
    @Environment(\.accessibilityReduceTransparency) private var reduce
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let rim = LinearGradient(
            colors: [.white.opacity(0.30), .white.opacity(0.10), .white.opacity(0.18)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        if reduce {
            shape.fill(Color(white: 0.12))
                .overlay {
                    if let tint {
                        shape.fill(
                            LinearGradient(
                                colors: [tint.opacity(0.24), Color.black.opacity(0.18)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
                .overlay(shape.strokeBorder(rim, lineWidth: 0.9))
        } else {
            shape.fill(.ultraThinMaterial)
                // Keep the backdrop luminous and genuinely glassy rather than dark/opaque.
                .overlay(
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(tint == nil ? 0.05 : 0.06),
                                Color(red: 0.06, green: 0.10, blue: 0.14).opacity(tint == nil ? 0.24 : 0.28),
                                Color.black.opacity(tint == nil ? 0.26 : 0.34),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                )
                .overlay {
                    if let tint {
                        shape.fill(
                            RadialGradient(
                                colors: [tint.opacity(0.25), tint.opacity(0.10), .clear],
                                center: UnitPoint(x: 0.14, y: 0.18),
                                startRadius: 12,
                                endRadius: 420
                            )
                        )
                    }
                }
                .overlay(
                    shape.strokeBorder(rim, lineWidth: 0.9)
                )
        }
    }
}

// Only this container observes frame progress. Its scroll content keeps
// the same identity and layout while the clipping edge moves.
private struct LyricsDrawer<Content: View>: View {
    @ObservedObject var motion: LyricsDrawerMotion
    let isOpen: Bool
    @State private var screenHeight: CGFloat?
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        let progress = CGFloat(motion.progress)
        if isOpen || progress > 0 {
            let visible = screenHeight ?? NSScreen.main?.visibleFrame.height ?? 900
            let drawerHeight = min(max(round(visible - 320), 340), 470)
            let height = drawerHeight + 29
            content(drawerHeight)
                .background(WindowScreenObserver { screenHeight = $0 }.allowsHitTesting(false).accessibilityHidden(true))
                .frame(height: height, alignment: .top)
                .offset(y: -16 * (1 - progress))
                .opacity(Double(progress * (2 - progress)))
                .frame(height: height * progress, alignment: .top)
                .clipped()
                .allowsHitTesting(isOpen)
                .transition(.identity)
        }
    }
}

struct ActivityPanel: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var lyrics: LyricsController
    @ObservedObject var media: MediaRemoteController
    @ObservedObject var tray: DropTrayManager
    @ObservedObject var airDrop: AirDropController
    @ObservedObject var updater: UpdateManager
    @State private var targeted = false
    @State private var tabSlideForward = true
    @State private var tabDragPosition: CGFloat?
    @State private var lastDragTab: ActivityTab?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let levels: MusicLevels
    let panelWidth: CGFloat
    let pinTray: () -> Void
    init(model: ActivityModel, levels: MusicLevels, panelWidth: CGFloat = 358, pinTray: @escaping () -> Void) {
        self.pinTray = pinTray
        self.levels = levels
        self.panelWidth = panelWidth
        self.model = model
        battery = model.battery
        receipts = model.receipts
        lyrics = model.lyrics
        media = model.media
        tray = model.tray
        airDrop = model.airDrop
        updater = model.updater
    }

    private var showingLyrics: Bool {
        model.selectedTab == .music && model.lyricsEnabled && lyrics.isPanelOpen
    }

    private var drawerAnimation: Animation? {
        reduceMotion ? nil : .timingCurve(0.22, 0.75, 0.24, 1, duration: 0.36)
    }

    private var tabSlideAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.40, dampingFraction: 0.84)
    }

    private var panelCornerRadius: CGFloat { showingLyrics ? 32 : 28 }

    private var tabTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: tabSlideForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: tabSlideForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private func switchTab(to tab: ActivityTab) {
        guard model.selectedTab != tab else { return }
        let tabs = ActivityTab.allCases
        let oldIndex = tabs.firstIndex(of: model.selectedTab) ?? 0
        let newIndex = tabs.firstIndex(of: tab) ?? 0
        tabSlideForward = newIndex >= oldIndex
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
        withAnimation(tabSlideAnimation) {
            model.selectTab(tab)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(model.showSettings ? "Settings" : model.showBattery ? "Battery" : "Live Activities")
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if battery.hasBattery {
                    Button {
                        withAnimation(drawerAnimation) {
                            model.showBattery.toggle()
                            if model.showBattery {
                                model.showSettings = false
                                model.closeLyrics()
                                battery.refreshEnergyDetails()
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            BudsHeader(buds: model.buds)
                            BatteryReadout(percent: battery.percentage, powered: battery.onExternalPower)
                        }
                            .fixedSize()
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(model.showBattery ? .white.opacity(0.14) : .clear, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .focusEffectDisabled()
                    .help("Battery & Energy Mode")
                    .accessibilityLabel("Battery controls")
                }
                Button {
                    withAnimation(drawerAnimation) {
                        if model.showBattery {
                            model.showBattery = false
                            return
                        }
                        model.showSettings.toggle()
                        if model.showSettings {
                            model.showBattery = false
                            model.closeLyrics()
                        }
                    }
                } label: {
                    Image(systemName: (model.showSettings || model.showBattery) ? "xmark" : "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.1), in: Circle())
                        .overlay(alignment: .topTrailing) {
                            if model.hasAvailableUpdate && !model.showSettings && !model.showBattery {
                                Circle()
                                    .fill(.mint)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 1, y: -1)
                            }
                        }
                }
                .buttonStyle(PressStyle())
                .focusEffectDisabled()
                .help(model.showSettings || model.showBattery ? "Back to Live Activities" : "Activity settings")
                .accessibilityLabel(model.showSettings || model.showBattery ? "Back to Live Activities" : "Activity settings")
            }
            .padding(.bottom, 12)

            if model.showBattery && battery.hasBattery {
                GalaxyBatteryRow(buds: model.buds)
                BatteryControlSection(battery: battery)
                    .transition(.opacity)
            } else if model.showSettings {
                ActivitySettings(model: model, receipts: receipts, updater: updater)
                    .transition(.opacity)
            } else {
                if updater.shouldShowBanner {
                    UpdateBannerSection(updater: updater)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }

                tabBar
                    .padding(.bottom, 12)

                ZStack(alignment: .top) {
                    switch model.selectedTab {
                    case .music:
                        VStack(spacing: 0) {
                            PlayerSection(
                                mediaController: model.media,
                                levels: levels,
                                lyrics: model.lyrics,
                                lyricsEnabled: model.lyricsEnabled,
                                onToggleLyrics: { model.toggleLyrics() }
                            )
                            LyricsDrawer(motion: lyrics.drawer, isOpen: showingLyrics) { drawerHeight in
                                VStack(spacing: 0) {
                                    separator
                                    InlineLyricsSection(
                                        media: model.media,
                                        lyrics: model.lyrics,
                                        onTogglePin: { model.toggleLyricsPin() },
                                        onClose: { model.closeLyrics() }, drawerHeight: drawerHeight
                                    )
                                }
                            }
                        }
                        .id("tab-music")
                        .transition(tabTransition)

                    case .fileTray:
                        FileSection(trayManager: model.tray, airDrop: model.airDrop, receipts: receipts, targeted: targeted, pinTray: pinTray)
                            .padding(14)
                            .background { tabCardBackground }
                            .id("tab-fileTray")
                            .transition(tabTransition)

                    case .clock:
                        ClockSection(clock: model.clock, controls: model.clockControls)
                            .padding(14)
                            .background { tabCardBackground }
                            .id("tab-clock")
                            .transition(tabTransition)
                    }
                }
                .clipped()


            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: panelWidth)
        .background {
            FrostedSurface(
                tint: model.selectedTab == .music && !model.showBattery && !model.showSettings && media.state.artwork != nil ? media.state.accentColor : nil,
                cornerRadius: panelCornerRadius
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(.cyan.opacity(0.8), lineWidth: 2).allowsHitTesting(false)
            }
        }
        .animation(tabSlideAnimation, value: model.selectedTab)
        .animation(drawerAnimation, value: showingLyrics)
        .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: media.state.accentColor)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: targeted)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            model.showBattery = false
            model.showSettings = false
            pinTray()
            switchTab(to: .fileTray)
            guard !providers.isEmpty else { return false }
            let group = DispatchGroup()
            let collected = OSAllocatedUnfairLock(initialState: [URL?](repeating: nil, count: providers.count))
            for (index, provider) in providers.enumerated() {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                    collected.withLock { $0[index] = url }
                }
            }
            group.notify(queue: .main) {
                let urls = collected.withLock { $0.compactMap { $0 } }
                guard !urls.isEmpty else { return }
                MainActor.assumeIsolated {
                    _ = model.tray.addFiles(urls: urls)
                }
            }
            return true
        }
        .environment(\.colorScheme, .dark)
        .focusEffectDisabled()
        .transaction { if reduceMotion { $0.disablesAnimations = true; $0.animation = nil } }
    }

    private var tabCardBackground: some View {
        let cardShape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return cardShape
            .fill(Color.white.opacity(0.065))
            .overlay(cardShape.strokeBorder(.white.opacity(0.11), lineWidth: 0.6))
    }

    private var availableTabs: [ActivityTab] {
        let configured = model.workspace.orderedEnabledTabModules().compactMap { ActivityTab(moduleID: $0) }
        return configured.isEmpty ? [.music] : configured
    }

    private var tabBar: some View {
        let tabs = availableTabs
        let count = CGFloat(tabs.count)
        let selectedIndex = CGFloat(tabs.firstIndex(of: model.selectedTab) ?? 0)

        return GeometryReader { geo in
            let inset: CGFloat = 3.5
            let innerWidth = max(geo.size.width - inset * 2, 1)
            let segmentWidth = innerWidth / count
            let restingX = inset + selectedIndex * segmentWidth
            let maxX = inset + (count - 1) * segmentWidth
            let thumbX: CGFloat = {
                guard let drag = tabDragPosition else { return restingX }
                if drag < inset { return inset - (inset - drag) * 0.16 }
                if drag > maxX { return maxX + (drag - maxX) * 0.16 }
                return drag
            }()
            let previewTab: ActivityTab = {
                guard let drag = tabDragPosition else { return model.selectedTab }
                let idx = min(max(Int(((drag - inset) / segmentWidth).rounded()), 0), tabs.count - 1)
                return tabs[idx]
            }()

            ZStack(alignment: .leading) {
                // Sliding frosted glass pill thumb.
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(tabDragPosition != nil ? 0.22 : 0.16))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(.white.opacity(tabDragPosition != nil ? 0.34 : 0.24), lineWidth: 0.7)
                    )
                    .shadow(color: .black.opacity(0.18), radius: tabDragPosition != nil ? 6 : 2, y: 1)
                    .frame(width: segmentWidth, height: max(geo.size.height - inset * 2, 1))
                    .offset(x: thumbX)
                    .scaleEffect(x: tabDragPosition != nil ? 1.03 : 1.0, y: tabDragPosition != nil ? 1.04 : 1.0)
                    .animation(tabDragPosition == nil ? tabSlideAnimation : nil, value: restingX)
                    .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.75), value: tabDragPosition != nil)

                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        let isSelected = previewTab == tab
                        Button {
                            switchTab(to: tab)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tab.symbol)
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(tab.title)
                                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                                if let dotColor = tabIndicatorColor(for: tab), !isSelected {
                                    Circle()
                                        .fill(dotColor)
                                        .frame(width: 5, height: 5)
                                }
                            }
                            .foregroundStyle(.white.opacity(isSelected ? 0.98 : 0.62))
                            .frame(width: segmentWidth, height: geo.size.height)
                            .contentShape(Capsule(style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .accessibilityLabel(tab.title)
                        .accessibilityAddTraits(model.selectedTab == tab ? .isSelected : [])
                    }
                }
                .padding(.horizontal, inset)
            }
            .contentShape(Capsule(style: .continuous))
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        let proposed = value.location.x - segmentWidth / 2
                        tabDragPosition = proposed
                        let clampedIndex = min(max(Int(((proposed - inset) / segmentWidth).rounded()), 0), tabs.count - 1)
                        let hovered = tabs[clampedIndex]
                        if lastDragTab != hovered {
                            lastDragTab = hovered
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                        }
                    }
                    .onEnded { value in
                        let proposed = value.predictedEndLocation.x - segmentWidth / 2
                        let targetIndex = min(max(Int(((proposed - inset) / segmentWidth).rounded()), 0), tabs.count - 1)
                        let target = tabs[targetIndex]
                        tabDragPosition = nil
                        lastDragTab = nil
                        switchTab(to: target)
                    }
            )
        }
        .frame(height: 33)
        .background {
            Capsule(style: .continuous)
                .fill(Color.white.opacity(0.06))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 0.6)
                )
        }
    }

    private func tabIndicatorColor(for tab: ActivityTab) -> Color? {
        switch tab {
        case .music:
            return media.state.isPlaying && media.state.hasMedia ? media.state.accentColor : nil
        case .fileTray:
            return (!tray.items.isEmpty || airDrop.status != nil) ? .cyan : nil
        case .clock:
            return model.clock.current != nil ? .orange : nil
        }
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.11)).frame(height: 0.7).padding(.vertical, 14)
    }
}

private struct ActivitySettings: View {
    @AppStorage("allowPlaybackAnalysis") private var analyzePlayback = false
    @ObservedObject var model: ActivityModel
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var updater: UpdateManager
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Always show battery % when idle", isOn: Binding(
                get: { model.alwaysShowBattery }, set: { model.setIdleBattery($0) }))
            Toggle("Audio-reactive bars on hover", isOn: $analyzePlayback)
                .help("Away from the pill, bars animate using playback timing without audio capture.")
            Toggle("Synchronized lyrics button", isOn: Binding(
                get: { model.lyricsEnabled }, set: { model.setLyricsEnabled($0) }))
            Button("Welcome & Permissions…") {
                model.showSettings = false
                WelcomeWindow.shared.show(model)
            }
            Menu("Connect player…") {
                ForEach(model.media.connectablePlayers, id: \.self) { id in
                    Button(model.media.playerName(id)) { model.media.connect(id) }
                }
            }
            Text("Browser controls use the selected tab and require JavaScript from Apple Events.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            Toggle("Icons only", isOn: Binding(get: { model.compact.iconsOnly },
                set: { model.setIconsOnly($0) }))
            Toggle("Show incoming AirDrops", isOn: Binding(get: { receipts.enabled },
                set: { receipts.setEnabled($0) }))
            if receipts.unavailable {
                Button("Allow Downloads access…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(.link)
            } else {
                Text("Checks transfer metadata on new files in Downloads.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Divider()
            WorkspaceSettingsSection(workspace: model.workspace, model: model)
            Divider()
            GestureSettings()
            Divider()
            Toggle("Check for updates automatically", isOn: Binding(
                get: { updater.autoCheckUpdates },
                set: { updater.setAutoCheckUpdates($0) }
            ))
            HStack(spacing: 8) {
                Button("Check for Updates…") {
                    updater.checkForUpdates(userInitiated: true)
                }
                .disabled({
                    if case .checking = updater.phase { return true }
                    if case .downloading = updater.phase { return true }
                    if case .verifying = updater.phase { return true }
                    if case .installing = updater.phase { return true }
                    return false
                }())
                Spacer(minLength: 4)
                updateStatusView
            }
            Divider()
            HStack {
                Text("Dynamic Pill " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev")).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh Music") { model.media.retryMusic() }
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private var updateStatusView: some View {
        switch updater.phase {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 5) {
                ProgressView().controlSize(.small)
                Text("Checking…").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        case .upToDate:
            Text("Up to date")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .available(let release):
            Text("v\(release.version.description) available")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.mint)
        case .downloading(_, let progress):
            Text("Downloading \(Int((progress * 100).rounded()))%")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .verifying:
            Text("Verifying…")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .installing:
            Text("Installing…")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .readyInFinder:
            Text("DMG ready in Finder")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.mint)
        case .error(let message, let releaseURL):
            HStack(spacing: 6) {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
                if let releaseURL {
                    Button("GitHub") { NSWorkspace.shared.open(releaseURL) }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
            }
        }
    }
}

private struct UpdateBannerSection: View {
    @ObservedObject var updater: UpdateManager
    @State private var showNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch updater.phase {
            case .available(let release):
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(.mint)
                    Text("Update available: v\(release.version.description)")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if !release.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(showNotes ? "Hide Notes" : "Notes") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showNotes.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    }
                }
                if showNotes {
                    ScrollView {
                        Text(release.releaseNotes)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.82))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 90)
                }
                HStack(spacing: 8) {
                    if release.canInstallInApp {
                        Button("Download & Install") {
                            updater.downloadAndInstall(release)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.mint)
                        .controlSize(.small)
                    }
                    Button("GitHub") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button("Skip") {
                        updater.skipUpdate(release)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }

            case .downloading(let release, let progress):
                HStack(spacing: 8) {
                    Text("Downloading v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress)
                    .tint(.mint)

            case .verifying(let release):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Verifying v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                }

            case .installing(let release):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Installing v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                }

            case .readyInFinder(let release, let url):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.mint)
                    Text("v\(release.version.description) verified & saved")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                }
                HStack(spacing: 8) {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.mint)
                    .controlSize(.small)
                    Spacer()
                    Button("Dismiss") {
                        updater.dismissReadyInFinder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }

            case .idle, .checking, .upToDate, .error:
                EmptyView()
            }
        }
        .padding(10)
        .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct GestureSettings: View {
    @AppStorage(GesturePreferences.tracksKey) private var tracks = true
    @AppStorage(GesturePreferences.volumeKey) private var volume = true
    @AppStorage(GesturePreferences.reverseTracksKey) private var reverseTracks = false
    @AppStorage(GesturePreferences.reverseVolumeKey) private var reverseVolume = false

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            GridRow {
                Text("Two-finger swipes").frame(maxWidth: .infinity, alignment: .leading)
                Text("Enable")
                Text("Invert")
            }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
            row("Tracks", symbol: "arrow.left.arrow.right", enabled: $tracks, inverted: $reverseTracks,
                hint: reverseTracks ? "Left skips forward" : "Right skips forward")
            row("Volume", symbol: "arrow.up.arrow.down", enabled: $volume, inverted: $reverseVolume,
                hint: reverseVolume ? "Down raises volume" : "Up raises volume")
        }
    }

    private func row(_ name: String, symbol: String, enabled: Binding<Bool>,
                     inverted: Binding<Bool>, hint: String) -> some View {
        GridRow {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(.mint).frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 12, weight: .medium))
                    Text(enabled.wrappedValue ? hint : "Off").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Enable " + name + " swipes", isOn: enabled).labelsHidden().gridColumnAlignment(.center)
            Toggle("Invert " + name + " swipes", isOn: inverted).labelsHidden().gridColumnAlignment(.center)
                .disabled(!enabled.wrappedValue)
        }
    }
}

private struct BatteryControlSection: View {
    @ObservedObject var battery: BatteryMonitor

    private var visibleModes: [EnergyMode] {
        battery.supportsHighPower ? EnergyMode.allCases : [.automatic, .lowPower]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Battery").font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if battery.isSwitchingEnergyMode {
                    ProgressView().controlSize(.small)
                }
                Text("\(battery.percentage)%")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.84))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Power Source: \(battery.powerSourceLabel)")
                Text(battery.chargeStatusLabel)
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.white.opacity(0.68))

            Divider().overlay(.white.opacity(0.1))

            VStack(alignment: .leading, spacing: 6) {
                Text("Energy Mode")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))

                ForEach(visibleModes, id: \.self) { mode in
                    let active = battery.energyMode == mode
                    Button {
                        battery.setEnergyMode(mode)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(active ? Color.accentColor : Color.white.opacity(0.14), in: Circle())
                            Text(mode.title)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(.white.opacity(active ? 0.98 : 0.82))
                            Spacer()
                            if active {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .disabled(battery.isSwitchingEnergyMode)
                }
            }

            if let error = battery.energyModeError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().overlay(.white.opacity(0.1))

            if battery.significantEnergyApps.isEmpty {
                Text("No Apps Using Significant Energy")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.58))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Using Significant Energy")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                    ForEach(battery.significantEnergyApps) { app in
                        HStack {
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text("\(Int(app.cpuPercent.rounded()))% CPU")
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        .font(.system(size: 11.5))
                    }
                }
            }

            Button {
                battery.openBatterySettings()
            } label: {
                HStack {
                    Text("Battery Settings…")
                    Spacer()
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.top, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct SensorLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.foregroundStyle(.green); configuration.title }
    }
}

struct MusicPreview: View {
    @ObservedObject var media: MediaRemoteController
    let levels: MusicLevels
    var body: some View {
        PlayerSection(mediaController: media, levels: levels, preview: true)
            .frame(width: 288)
            .background { if media.otherPlayers.isEmpty { FrostedSurface(tint: media.state.artwork == nil ? nil : media.state.accentColor) } }
            .environment(\.colorScheme, .dark)
    }
}

private struct PlayerSection: View {
    let levels: MusicLevels
    let preview: Bool
    let lyrics: LyricsController?
    let lyricsEnabled: Bool
    let onToggleLyrics: (() -> Void)?
    init(
        mediaController: MediaRemoteController,
        levels: MusicLevels,
        preview: Bool = false,
        lyrics: LyricsController? = nil,
        lyricsEnabled: Bool = false,
        onToggleLyrics: (() -> Void)? = nil
    ) {
        self.mediaController = mediaController
        self.levels = levels
        self.preview = preview
        self.lyrics = lyrics
        self.lyricsEnabled = lyricsEnabled
        self.onToggleLyrics = onToggleLyrics
    }
    @ObservedObject var mediaController: MediaRemoteController
    @State private var dragProgress: Double?
    @State private var isHoveringScrubber = false
    @State private var isHoveringHeader = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var displayedProgress: Double { dragProgress ?? mediaController.state.progress }
    private var displayedElapsed: Double {
        if let dragProgress { return dragProgress * mediaController.state.duration }
        return mediaController.state.elapsedTime
    }
    private var displayedRemaining: Double { max(0, mediaController.state.duration - displayedElapsed) }
    private var state: NowPlayingState { mediaController.state }

    var body: some View {
        VStack(spacing: -12) {
            frontCard
                .id(state.sourceBundleID)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(y: 20).combined(with: .opacity),
                    removal: .scale(scale: 0.96).combined(with: .opacity)))
                .zIndex(3)
            if !mediaController.otherPlayers.isEmpty {
                VStack(spacing: -12) {
                    ForEach(mediaController.otherPlayers.prefix(2), id: \.sourceBundleID) { player in
                        Button { mediaController.selectPlayer(player.sourceBundleID) } label: {
                            HStack(spacing: 8) {
                                CoverTile(face: CoverFace(art: player.artwork ?? player.sourceAppIcon),
                                          side: 23, radius: 6, tint: .white)
                                Text(player.title).font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 2)
                                if player.sourceAppName != player.title {
                                    Text(player.sourceAppName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }

                            }.padding(.horizontal, 12).frame(height: 37).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .padding(.top, 14).padding(.bottom, 3)
                        .background(Color(red: 0.24, green: 0.31, blue: 0.37), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .padding(.horizontal, player.sourceBundleID == mediaController.otherPlayers.first?.sourceBundleID ? 0 : 8)
                        .zIndex(player.sourceBundleID == mediaController.otherPlayers.first?.sourceBundleID ? 2 : 1)
                        .help("Bring " + player.sourceAppName + " to the front")
                    }
                    if mediaController.otherPlayers.count > 2 {
                        Menu("More players (\(mediaController.otherPlayers.count - 2))") {
                            ForEach(mediaController.otherPlayers.dropFirst(2), id: \.sourceBundleID) { player in
                                Button(player.sourceAppName + " · " + player.title) {
                                    mediaController.selectPlayer(player.sourceBundleID)
                                }
                            }
                        }.padding(.horizontal, 12).padding(.top, 17).padding(.bottom, 6)
                    }
                }

                .padding(.horizontal, 8)
                .disabled(mediaController.isScrubbing)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(TrackSwipeRegion(media: mediaController))
        .animation(reduceMotion ? nil : .smooth(duration: 0.32),
                   value: mediaController.otherPlayers.map(\.sourceBundleID))
    }

    private var frontCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button { mediaController.openMusicApp() } label: {
                    HStack(spacing: 12) {
                        PlayerCover(animator: mediaController.cover)
                        VStack(alignment: .leading, spacing: 3) {
                            RollingTrackTitle(
                                text: state.hasMedia ? state.title : mediaController.musicAccessDenied ? "Allow Music access" : "Not Playing",
                                hovered: isHoveringHeader,
                                reduceMotion: reduceMotion
                            )
                            if !(mediaController.musicAccessDenied && !state.hasMedia) {
                                Text(mediaSubtitle)
                                    .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        if state.isPlaying {
                            LiveWaveform(levels: levels)
                        }
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        isHoveringHeader = hovering
                    }
                }
                .buttonStyle(PressStyle())
                .focusEffectDisabled()
                .help(state.hasMedia && !state.sourceAppName.isEmpty ? "Open \(state.sourceAppName)" : "Open Music")
                .accessibilityLabel(state.hasMedia && !state.sourceAppName.isEmpty ? "Open \(state.sourceAppName)" : "Open Music")

                if mediaController.musicAccessDenied && !state.hasMedia {
                    Button("Open Automation settings") { mediaController.openAutomationSettings() }
                        .buttonStyle(.link)
                } else if !state.hasMedia && !state.isPlaying {
                    Button { mediaController.retryMusic() } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }.buttonStyle(.plain).help("Refresh Music")
                }
            }
            if !state.hasMedia {
                // Idle shortcuts below also work without Automation access.
                EmptyView()
            } else if !mediaController.canTransport {
                Button { mediaController.openMusicApp() } label: {
                    Label("Open " + state.sourceAppName, systemImage: "arrow.up.forward.app")
                        .font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.07), in: Capsule())
                }.buttonStyle(.plain)
            } else {
                if state.duration > 0 {
                    HStack(spacing: 9) {
                        Text(formatTime(displayedElapsed)).fixedSize()
                        scrubberBar
                        Text("−" + formatTime(displayedRemaining)).fixedSize()
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                }
                ZStack {
                    // Keep the 5 transport buttons dead-centered inside the card.
                    HStack(spacing: preview ? 40 : (lyricsEnabled ? 10 : 19)) {
                        controlButton(systemName: "backward.fill", size: preview ? 23 : 17) {
                            mediaController.previousTrack()
                        }.help("Previous track")
                        if !preview {
                            controlButton(systemName: "gobackward.10", size: 18) { mediaController.skipBackward(10) }
                        }
                        controlButton(systemName: state.isPlaying ? "pause.fill" : "play.fill", size: 26) {
                            mediaController.togglePlayPause()
                        }.accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                        if !preview {
                            controlButton(systemName: "goforward.10", size: 18) { mediaController.skipForward(10) }
                        }
                        controlButton(systemName: "forward.fill", size: preview ? 23 : 17) {
                            mediaController.nextTrack()
                        }.help("Next track")
                    }
                    if !preview && lyricsEnabled {
                        HStack {
                            Spacer()
                            lyricsButton
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .disabled(mediaController.sendingToggle)
            }
            if let message = mediaController.toggleHint {
                Text(message).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if mediaController.idle && !preview {
                HStack(spacing: 8) {
                    shortcut("Music", id: PlaybackDeck.music)
                    shortcut("Spotify", id: PlaybackDeck.spotify)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: state.title)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: state.isPlaying)
        .padding(preview ? 16 : 12)
        .background {
            let cardShape = RoundedRectangle(cornerRadius: preview ? 26 : 22, style: .continuous)
            cardShape
                .fill(mediaController.otherPlayers.isEmpty
                      ? Color.white.opacity(preview ? 0.04 : 0.075)
                      : Color(red: 0.15, green: 0.19, blue: 0.23).opacity(0.88))
                .overlay(
                    cardShape.strokeBorder(.white.opacity(0.11), lineWidth: 0.6)
                )
        }
        .onChange(of: state.sourceBundleID) { _, _ in
            dragProgress = nil
            mediaController.cancelScrubbing()
        }
        .contentShape(RoundedRectangle(cornerRadius: preview ? 26 : 22, style: .continuous))
    }

    private func shortcut(_ name: String, id: String) -> some View {
        Button { mediaController.openPlayer(id) } label: {
            HStack(spacing: 6) {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable().frame(width: 22, height: 22)
                } else {
                    Image(systemName: "music.note")
                }
                Text(name).font(.system(size: 12, weight: .semibold))
                Image(systemName: "arrow.up.right").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(.white.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Open " + name)
    }

    private var scrubberBar: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(0, min(width, width * CGFloat(displayedProgress)))
            let barHeight: CGFloat = isHoveringScrubber || dragProgress != nil ? 11 : 9

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(.white.opacity(0.18))
                    .frame(height: barHeight)

                Capsule(style: .continuous)
                    .fill(.white.opacity(0.57))
                    .frame(width: fillWidth, height: barHeight)
                    .animation(!reduceMotion && dragProgress == nil ? .linear(duration: 0.11) : nil, value: fillWidth)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                    isHoveringScrubber = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let pct = min(max(Double(value.location.x / width), 0), 1)
                        if dragProgress == nil {
                            mediaController.beginScrubbing()
                        }
                        dragProgress = pct
                        mediaController.updateScrubbing(progress: pct)
                    }
                    .onEnded { value in
                        let pct = min(max(Double(value.location.x / width), 0), 1)
                        dragProgress = nil
                        mediaController.endScrubbing(progress: pct)
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                    }
            )
        }
        .frame(height: 16)
    }

    @ViewBuilder
    private var lyricsButton: some View {
        if let lyrics {
            LyricsToggleButton(lyrics: lyrics, accentColor: state.accentColor, onToggle: onToggleLyrics)
        }
    }

    private func controlButton(systemName: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private var mediaSubtitle: String {
        guard state.hasMedia else { return "Start music or browser media" }
        if state.artist == "Audio output" { return state.artist }
        let detail = state.artist.isEmpty ? state.album : state.artist
        if !detail.isEmpty && !state.sourceAppName.isEmpty && (state.sourceBundleID != "com.apple.Music" || !mediaController.otherPlayers.isEmpty) {
            return "\(detail) · \(state.sourceAppName)"
        }
        return detail.isEmpty ? (state.sourceAppName.isEmpty ? "Playing" : state.sourceAppName) : detail
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}

// Compositing the dial as one fixed-size view keeps the symbol and both
// rings concentric when the preset row disappears and the panel resizes.
private struct RollingTrackTitle: View {
    let text: String
    let hovered: Bool
    let reduceMotion: Bool
    @State private var rollStart: Date = Date()
    @State private var introOffset: CGFloat = 0

    private var naturalWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
    }

    var body: some View {
        GeometryReader { geo in
            let available = max(1, geo.size.width)
            let overflow = max(0, naturalWidth - available)
            let activeRoll = !reduceMotion && overflow > 1

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !activeRoll)) { context in
                let offsetX = activeRoll ? scrollOffset(at: context.date, overflow: overflow) : 0
                let rollingLeftEdge = offsetX < -0.5 ? 0.06 : 0.0
                Text(text)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.opacity)
                    .offset(x: offsetX + introOffset)
                    .frame(width: available, alignment: .leading)
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(rollingLeftEdge > 0 ? 0 : 1), location: 0),
                                .init(color: .white, location: rollingLeftEdge),
                                .init(color: .white, location: overflow > 1 ? 0.88 : 1),
                                .init(color: .white.opacity(overflow > 1 ? 0.08 : 1), location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
        }
        .frame(height: 20)
        .onAppear { rollStart = Date() }
        .onChange(of: text) { _, _ in
            triggerIntroRoll()
        }
        .onChange(of: hovered) { _, isHovered in
            guard isHovered, !reduceMotion else { return }
            rollStart = Date()
            if naturalWidth <= 190 {
                introOffset = 5
                withAnimation(.spring(duration: 0.34, bounce: 0.12)) {
                    introOffset = 0
                }
            }
        }
    }

    private func triggerIntroRoll() {
        rollStart = Date()
        guard !reduceMotion else { introOffset = 0; return }
        introOffset = 7
        withAnimation(.spring(duration: 0.36, bounce: 0.08)) {
            introOffset = 0
        }
    }

    private func scrollOffset(at date: Date, overflow: CGFloat) -> CGFloat {
        let elapsed = max(0, date.timeIntervalSince(rollStart))
        let hold = hovered ? 0.45 : 0.95
        let travel = max(1.0, Double(overflow) / 30.0)
        let cycle = hold * 2 + travel * 2
        let t = elapsed.truncatingRemainder(dividingBy: cycle)
        let ease: (Double) -> CGFloat = { u in
            let c = min(1, max(0, u))
            return CGFloat(c * c * (3 - 2 * c))
        }
        if t < hold { return 0 }
        if t < hold + travel { return -overflow * ease((t - hold) / travel) }
        if t < hold * 2 + travel { return -overflow }
        return -overflow * (1 - ease((t - hold * 2 - travel) / travel))
    }
}

struct TimerDial: View {
    let fraction: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.orange.opacity(0.18), lineWidth: 3)
            Circle().trim(from: 0, to: fraction)
                .stroke(.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: fraction)
            Image(systemName: "timer")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
        }
        .frame(width: 40, height: 40)
        .padding(2) // Keep the entire 3-point stroke inside the compositing layer.
        .drawingGroup()
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

private struct FileSection: View {
    @ObservedObject var trayManager: DropTrayManager
    @ObservedObject var airDrop: AirDropController
    @ObservedObject var receipts: AirDropReceipts
    let targeted: Bool
    let pinTray: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 7) {
                Text("File Tray").font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
                if !trayManager.items.isEmpty {
                    Button("Clear") { trayManager.clearAll() }.disabled(trayManager.importing)
                        .foregroundStyle(.white.opacity(0.68))
                }
                Button { pinTray(); trayManager.pasteFromClipboard() } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .padding(.horizontal, 9).frame(height: 26)
                        .background(.white.opacity(0.09), in: Capsule())
                }
                Button {
                    airDrop.present(trayManager.items.map(\.url))
                } label: {
                    HStack(spacing: 4) {
                        if let status = airDrop.status {
                            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || status != .active)) { context in
                                TransferMark(status: status, phase: (context.date.timeIntervalSinceReferenceDate / 1.25).truncatingRemainder(dividingBy: 1), compact: true)
                            }
                        } else { AirDropMark() }
                        Text(trayManager.items.count > 1 ? "AirDrop All" : "AirDrop")
                    }
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(.cyan.opacity(0.12), in: Capsule())
                }
                .disabled(airDrop.isPresenting || trayManager.importing)
            }
            .font(.system(size: 11.5, weight: .medium))
            .buttonStyle(PressStyle())

            if trayManager.items.isEmpty {
                Label(targeted ? "Release to add files" : "Drop files here or on the pill", systemImage: "tray.and.arrow.down")
                    .foregroundStyle(targeted ? Color.cyan : .white.opacity(0.58))
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(.white.opacity(0.033), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(trayManager.items) { item in trayItemCard(item) }
                    }
                }.frame(height: 90)
            }
            if trayManager.importing {
                Text("Adding files…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else if let message = trayManager.notice {
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
            } else if let url = receipts.latest {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    HStack {
                        AirDropMark()
                        Text("Received \(url.lastPathComponent)").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "folder")
                    }
                }.buttonStyle(.plain).font(.system(size: 12))
            } else if let message = airDrop.message {
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: trayManager.notice)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: trayManager.items)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: targeted)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: receipts.latest)
    }

    private func trayItemCard(_ item: TrayItem) -> some View {
        VStack(spacing: 5) {
            Image(nsImage: trayManager.icon(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 32, height: 32)

            Text(item.fileName)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .frame(width: 66)

            HStack(spacing: 6) {
                Button { airDrop.present([item.url]) } label: {
                    AirDropMark()
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.cyan)
                }
                .buttonStyle(PressStyle())
                .disabled(airDrop.isPresenting)
                .help("AirDrop \(item.fileName)")
                .accessibilityLabel("AirDrop \(item.fileName)")

                SharePickerButton(url: item.url)

                Button {
                    trayManager.reveal(item)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(PressStyle())

                Button {
                    trayManager.remove(item)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(count: 2) {
            trayManager.open(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
    }

}
private struct LyricsToggleButton: View {
    @ObservedObject var lyrics: LyricsController
    let accentColor: Color
    let onToggle: (() -> Void)?

    var body: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            onToggle?()
        } label: {
            Image(systemName: lyrics.isPanelOpen ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(lyrics.isPanelOpen ? .white : .white.opacity(0.84))
                .frame(width: 30, height: 30)
                .background {
                    Circle()
                        .fill(lyrics.isPanelOpen ? accentColor.opacity(0.55) : Color.white.opacity(0.08))
                        .overlay(
                            Circle().strokeBorder(
                                lyrics.isPanelOpen ? .white.opacity(0.35) : .white.opacity(0.12),
                                lineWidth: 0.7
                            )
                        )
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(lyrics.isPanelOpen ? "Hide synchronized lyrics" : "Show synchronized lyrics")
        .accessibilityLabel(lyrics.isPanelOpen ? "Hide lyrics" : "Show lyrics")
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Response(label: configuration.label, pressed: configuration.isPressed)
    }

    private struct Response: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            label
                .contentShape(Rectangle())
                .scaleEffect(reduceMotion ? 1 : pressed ? 0.965 : hovering && enabled ? 1.025 : 1)
                .brightness(enabled && hovering ? 0.07 : 0)
                .opacity(pressed ? 0.8 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: hovering)
                .animation(reduceMotion ? nil : .smooth(duration: pressed ? 0.13 : 0.24), value: pressed)
                .onHover { hovering = $0 }
        }
    }
}

private struct SharePickerButton: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 16, height: 14))
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share")
        button.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        button.target = context.coordinator
        button.action = #selector(Coordinator.openPicker(_:))
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.url = url
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject {
        var url: URL
        init(url: URL) { self.url = url }

        @MainActor @objc func openPicker(_ sender: NSButton) {
            let picker = NSSharingServicePicker(items: [url])
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}

private struct ClockSection: View {
    @ObservedObject var clock: ClockActivity
    @ObservedObject var controls: ClockControls

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: clock.current?.stopwatch == true ? "stopwatch.fill" : "timer")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(clock.current?.text ?? "No active timer")
                        .font(.system(size: 18, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                    Text(statusSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let current = clock.current, !current.stopwatch {
                    Button(current.paused ? "Resume" : "Pause") {
                        controls.perform(current.paused ? .resume : .pause, clock: clock)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)
                    .disabled(controls.busy)

                    Button("Reset") {
                        controls.perform(.reset, clock: clock)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controls.busy)
                }
            }

            HStack(spacing: 8) {
                ForEach([5, 15, 25], id: \.self) { mins in
                    Button("\(mins)m") {
                        controls.perform(.start(mins), clock: clock)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controls.busy)
                    .accessibilityLabel("Start \(mins)-minute timer")
                }
                Spacer()
                Button("Open Clock") {
                    controls.openClockApp()
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }

            if let message = controls.message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange.opacity(0.9))
            }
            if controls.needsAccessibility {
                Button("Allow Accessibility for Clock controls…") {
                    controls.openAccessibilitySettings()
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }
        }
    }

    private var statusSubtitle: String {
        guard let current = clock.current else { return "Start a quick timer using Apple Clock" }
        if current.stopwatch { return "Stopwatch running" }
        return current.paused ? "Paused" : "Running"
    }
}

private struct WorkspaceSettingsSection: View {
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var model: ActivityModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Workspace")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Picker("Presentation", selection: Binding(
                get: { workspace.presentationMode },
                set: { workspace.setPresentationMode($0) }
            )) {
                ForEach(PresentationMode.allCases) { mode in
                    Text(mode.shortTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Picker("Compact layout", selection: Binding(
                get: { workspace.compactLayout },
                set: { workspace.setCompactLayout($0) }
            )) {
                ForEach(CompactLayoutMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Picker("Ordering", selection: Binding(
                get: { workspace.orderMode },
                set: { workspace.setOrderMode($0) }
            )) {
                ForEach(ActivityOrderMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Picker("Displays", selection: Binding(
                get: { workspace.displaySelection },
                set: { mode in
                    workspace.setDisplaySelection(mode)
                    if mode == .specific && workspace.preferredDisplayID == nil {
                        workspace.setPreferredDisplayID(DisplayResolver.connectedDisplays().first?.id)
                    }
                }
            )) {
                ForEach(DisplaySelectionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            if workspace.displaySelection == .specific {
                let displays = DisplayResolver.connectedDisplays()
                if !displays.isEmpty {
                    Picker("Target screen", selection: Binding(
                        get: { workspace.preferredDisplayID ?? displays[0].id },
                        set: { workspace.setPreferredDisplayID($0) }
                    )) {
                        ForEach(displays) { display in
                            Text(display.hasNotch ? "\(display.name) (Notch)" : display.name).tag(display.id)
                        }
                    }
                }
            }

            Toggle("Hide capsule in fullscreen apps", isOn: Binding(
                get: { workspace.hideInFullscreen },
                set: { workspace.setHideInFullscreen($0) }
            ))

            HStack {
                Text("Command palette")
                Spacer()
                Text(workspace.commandPaletteShortcut.displayString)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }

            Divider()
            KeepAwakeToggleRow(keepAwake: model.keepAwake)
            if !model.audioOutputs.devices.isEmpty {
                AudioOutputPickerRow(audioOutputs: model.audioOutputs)
            }
            Divider()
            Toggle("Hide notch with black top bar", isOn: Binding(
                get: { workspace.hideNotchEnabled },
                set: { workspace.setHideNotchEnabled($0) }
            ))
            Divider()
            NotchCustomizationSection(workspace: workspace, model: model)
            Divider()
            Picker("Knock gesture", selection: Binding(
                get: { workspace.knockModifier },
                set: { workspace.setKnockModifier($0) }
            )) {
                ForEach(KnockModifier.allCases) { modifier in
                    Text(modifier.title).tag(modifier)
                }
            }
            Picker("Alt HUD style", selection: Binding(
                get: { workspace.altHUDStyle },
                set: { workspace.setAltHUDStyle($0) }
            )) {
                ForEach(AltHUDStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            Toggle("Caps Lock HUD", isOn: Binding(
                get: { workspace.capsLockHUDEnabled },
                set: { workspace.setCapsLockHUDEnabled($0) }
            ))
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Full charge alert")
                    Spacer()
                    Text("\(workspace.fullChargeThreshold)%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(workspace.fullChargeThreshold) },
                        set: { workspace.setFullChargeThreshold(Int($0.rounded())) }
                    ),
                    in: Double(WorkspacePreferences.fullChargeThresholdRange.lowerBound)...Double(WorkspacePreferences.fullChargeThresholdRange.upperBound),
                    step: 1
                )
            }
            Toggle("Low battery alert sound", isOn: Binding(
                get: { workspace.lowBatterySoundEnabled },
                set: { workspace.setLowBatterySoundEnabled($0) }
            ))
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Peripheral low battery alert")
                    Spacer()
                    Text("\(workspace.lowPeripheralBatteryThreshold)%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { Double(workspace.lowPeripheralBatteryThreshold) },
                        set: { workspace.setLowPeripheralBatteryThreshold(Int($0.rounded())) }
                    ),
                    in: Double(WorkspacePreferences.lowPeripheralBatteryThresholdRange.lowerBound)...Double(WorkspacePreferences.lowPeripheralBatteryThresholdRange.upperBound),
                    step: 1
                )
                if !model.peripherals.peripherals.isEmpty {
                    ForEach(model.peripherals.peripherals) { device in
                        HStack(spacing: 6) {
                            Image(systemName: device.kind.symbol)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Text(device.name)
                                .font(.system(size: 10.5))
                                .lineLimit(1)
                            Spacer()
                            Text("\(device.percentage)%")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(device.percentage <= workspace.lowPeripheralBatteryThreshold ? .orange : .secondary)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Panel size")
                    Spacer()
                    Text("\(Int(workspace.panelWidth.rounded())) × \(Int(workspace.panelHeight.rounded()))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button("Reset Size") {
                        workspace.resetPanelSize()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                HStack(spacing: 6) {
                    Text("W").font(.system(size: 10)).foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { workspace.panelWidth },
                            set: { workspace.setPanelWidth($0) }
                        ),
                        in: WorkspacePreferences.panelWidthRange
                    )
                }
                HStack(spacing: 6) {
                    Text("H").font(.system(size: 10)).foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { workspace.panelHeight },
                            set: { workspace.setPanelHeight($0) }
                        ),
                        in: WorkspacePreferences.panelHeightRange
                    )
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                let isPriority = workspace.orderMode == .automaticPriority
                let list = isPriority ? workspace.automaticPriorityOrder : workspace.fixedOrder
                Text(isPriority ? "Modules (Priority Order)" : "Modules (Fixed Order)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                ForEach(Array(list.enumerated()), id: \.element) { index, id in
                    HStack(spacing: 6) {
                        Toggle(isOn: Binding(
                            get: { workspace.isEnabled(id) },
                            set: { enabled in
                                workspace.setEnabled(enabled, for: id)
                                if id == .lyrics { model.setLyricsEnabled(enabled) }
                            }
                        )) {
                            Label(id.title, systemImage: id.symbol)
                                .font(.system(size: 11))
                        }
                        Spacer()
                        if id.hasExpandedTab {
                            Button(workspace.isDetached(id) ? "Re-attach" : "Detach") {
                                workspace.toggleDetached(id)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                            .disabled(!workspace.isEnabled(id))
                            .help("Detach tab into its own menu-bar popover")
                        }
                        Button(workspace.alwaysShow(id) ? "Pinned" : "Auto") {
                            workspace.setAlwaysShow(!workspace.alwaysShow(id), for: id)
                            if id == .power { model.setIdleBattery(workspace.alwaysShow(.power)) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Toggle Always show when inactive")

                        Button {
                            workspace.moveModule(id, offset: -1, inPriorityOrder: isPriority)
                        } label: { Image(systemName: "chevron.up").font(.system(size: 9)) }
                        .buttonStyle(.plain)
                        .disabled(index == 0)
                        .accessibilityLabel("Move \(id.title) up")

                        Button {
                            workspace.moveModule(id, offset: 1, inPriorityOrder: isPriority)
                        } label: { Image(systemName: "chevron.down").font(.system(size: 9)) }
                        .buttonStyle(.plain)
                        .disabled(index == list.count - 1)
                        .accessibilityLabel("Move \(id.title) down")
                    }
                }
            }
        }
    }
}

private struct KeepAwakeToggleRow: View {
    @ObservedObject var keepAwake: KeepAwakeController

    var body: some View {
        Toggle("Keep Awake", isOn: Binding(
            get: { keepAwake.isActive },
            set: { keepAwake.setEnabled($0) }
        ))
        .help("Prevent display sleep while active.")
    }
}

private struct AudioOutputPickerRow: View {
    @ObservedObject var audioOutputs: AudioOutputSwitcher

    var body: some View {
        Picker("Audio output", selection: Binding(
            get: { audioOutputs.defaultDeviceID ?? audioOutputs.devices.first?.id ?? 0 },
            set: { selectedID in
                if let device = audioOutputs.devices.first(where: { $0.id == selectedID }) {
                    _ = audioOutputs.select(device)
                }
            }
        )) {
            ForEach(audioOutputs.devices) { device in
                Label(device.name, systemImage: device.symbol).tag(device.id)
            }
        }
    }
}

private struct NotchCustomizationSection: View {
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var model: ActivityModel

    private var activeDisplay: DisplayInfo? {
        let displays = DisplayResolver.connectedDisplays()
        return DisplayResolver.resolve(
            displays: displays,
            selection: workspace.displaySelection,
            preferredID: workspace.preferredDisplayID
        ).first ?? displays.first
    }

    private var resolvedMetrics: ResolvedNotchMetrics? {
        guard let display = activeDisplay else { return nil }
        return DeviceDisplayProfile.resolveMetrics(
            for: display,
            mode: workspace.deviceProfilePreset,
            override: workspace.override(for: display.id),
            defaultWingPadding: workspace.notchWingPadding,
            defaultMaxWidth: workspace.notchMaxWidth,
            defaultCapsuleHeight: workspace.capsuleHeight,
            defaultCornerRadius: workspace.capsuleCornerRadius,
            defaultFloatingTopInset: workspace.floatingTopInset
        )
    }

    private func updateOverride(_ displayID: UInt32, mutate: (inout CustomDisplayMetrics) -> Void) {
        var current = workspace.override(for: displayID) ?? CustomDisplayMetrics()
        mutate(&current)
        workspace.setDisplayOverride(current, for: displayID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Device & Notch Size")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            if let metrics = resolvedMetrics {
                Text("Detected: \(metrics.summary)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Picker("Device profile", selection: Binding(
                get: { workspace.deviceProfilePreset },
                set: { workspace.setDeviceProfilePreset($0) }
            )) {
                ForEach(DeviceProfilePreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }

            if let display = activeDisplay, let metrics = resolvedMetrics {
                let currentOverride = workspace.override(for: display.id)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(currentOverride?.notchWidth == nil ? "Notch W (Auto)" : "Notch W")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Stepper(
                            "\(Int(metrics.notchWidth.rounded())) pt",
                            value: Binding(
                                get: { Double(metrics.notchWidth) },
                                set: { newValue in
                                    updateOverride(display.id) { $0.notchWidth = min(max(newValue, 120), 420) }
                                }
                            ),
                            in: 120...420,
                            step: 2
                        )
                        .font(.system(size: 10.5, design: .monospaced))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(currentOverride?.notchHeight == nil ? "Notch H (Auto)" : "Notch H")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Stepper(
                            "\(Int(metrics.notchHeight.rounded())) pt",
                            value: Binding(
                                get: { Double(metrics.notchHeight) },
                                set: { newValue in
                                    updateOverride(display.id) { $0.notchHeight = min(max(newValue, 28), 64) }
                                }
                            ),
                            in: 28...64,
                            step: 1
                        )
                        .font(.system(size: 10.5, design: .monospaced))
                    }
                }
            }

            Picker("Size preset", selection: Binding(
                get: { workspace.notchSizePreset },
                set: { workspace.applyNotchSizePreset($0) }
            )) {
                ForEach(NotchSizePreset.allCases) { preset in
                    Text(preset == .compact ? "Compact" : preset.title).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .help("Compact is menu-bar safe for dense apps like Blender.")

            sliderRow(
                "Wing padding",
                value: Binding(get: { workspace.notchWingPadding }, set: { workspace.setNotchWingPadding($0) }),
                range: WorkspacePreferences.wingPaddingRange,
                step: 1
            )
            sliderRow(
                "Max width",
                value: Binding(get: { workspace.notchMaxWidth }, set: { workspace.setNotchMaxWidth($0) }),
                range: WorkspacePreferences.maxWidthRange,
                step: 2
            )
            sliderRow(
                "Height",
                value: Binding(get: { workspace.capsuleHeight }, set: { workspace.setCapsuleHeight($0) }),
                range: WorkspacePreferences.capsuleHeightRange,
                step: 1
            )
            sliderRow(
                "Corner radius",
                value: Binding(get: { workspace.capsuleCornerRadius }, set: { workspace.setCapsuleCornerRadius($0) }),
                range: WorkspacePreferences.cornerRadiusRange,
                step: 1
            )
            sliderRow(
                "Top inset",
                value: Binding(get: { workspace.floatingTopInset }, set: { workspace.setFloatingTopInset($0) }),
                range: WorkspacePreferences.floatingTopInsetRange,
                step: 1
            )

            HStack {
                Spacer()
                Button("Reset to Detected") {
                    workspace.resetNotchGeometry(for: activeDisplay?.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Divider()

            Text("Liquid Reveal")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Toggle("Liquid-glow reveal", isOn: Binding(
                get: { workspace.liquidRevealEnabled },
                set: { workspace.setLiquidRevealEnabled($0) }
            ))

            HStack(spacing: 8) {
                Picker("Glow style", selection: Binding(
                    get: { workspace.liquidGlowStyle },
                    set: { workspace.setLiquidGlowStyle($0) }
                )) {
                    ForEach(LiquidGlowStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                Button("Preview Splash") {
                    model.onPreviewLiquidReveal?()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5))
                Spacer()
                Text("\(Int(value.wrappedValue.rounded())) pt")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
        }
    }
}

struct DetachedTabContent: View {
    let tab: ActivityTab
    @ObservedObject var model: ActivityModel
    @ObservedObject var levels: MusicLevels
    let pinTray: () -> Void
    let onReattach: () -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label(tab.title, systemImage: tab.symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Re-attach") {
                    onReattach()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityLabel("Re-attach \(tab.title) tab")
            }
            .padding(.bottom, 10)

            switch tab {
            case .music:
                PlayerSection(
                    mediaController: model.media,
                    levels: levels,
                    lyrics: model.lyrics,
                    lyricsEnabled: model.lyricsEnabled,
                    onToggleLyrics: { model.toggleLyrics() }
                )
            case .fileTray:
                FileSection(
                    trayManager: model.tray,
                    airDrop: model.airDrop,
                    receipts: model.receipts,
                    targeted: targeted,
                    pinTray: pinTray
                )
                .padding(14)
                .background(cardBackground)
            case .clock:
                ClockSection(clock: model.clock, controls: model.clockControls)
                    .padding(14)
                    .background(cardBackground)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 358)
        .background { FrostedSurface(cornerRadius: 24) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard tab == .fileTray, !providers.isEmpty else { return false }
            pinTray()
            let group = DispatchGroup()
            let collected = OSAllocatedUnfairLock(initialState: [URL?](repeating: nil, count: providers.count))
            for (index, provider) in providers.enumerated() {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                    collected.withLock { $0[index] = url }
                }
            }
            group.notify(queue: .main) {
                let urls = collected.withLock { $0.compactMap { $0 } }
                guard !urls.isEmpty else { return }
                MainActor.assumeIsolated {
                    _ = model.tray.addFiles(urls: urls)
                }
            }
            return true
        }
        .environment(\.colorScheme, .dark)
        .focusEffectDisabled()
    }

    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return shape
            .fill(Color.white.opacity(0.065))
            .overlay(shape.strokeBorder(.white.opacity(0.11), lineWidth: 0.6))
    }
}
