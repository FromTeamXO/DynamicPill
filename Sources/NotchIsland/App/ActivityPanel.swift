import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

private struct FrostedSurface: View {
    var tint: Color? = nil
    var cornerRadius: CGFloat = 28

    var body: some View {
        ObsidianTitaniumSurface(
            tint: tint,
            tintStrength: 0.18,
            cornerRadius: cornerRadius,
            lineWidth: 0.65
        )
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

private struct PanelTopHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct PanelBodyHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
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
    @ObservedObject var systemStats: SystemStatsReader
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var volumes: VolumeMountMonitor
    @ObservedObject var meetingKit: MeetingSurvivalController
    @ObservedObject var focusTimer: FocusTimerController
    @ObservedObject var cleaningLock: KeyboardCleaningLock
    @ObservedObject var teleprompter: TeleprompterController
    @ObservedObject var cameraMirror: CameraMirrorController
    @ObservedObject var terminal: NotchTerminalController
    @ObservedObject var keystrokeHUD: KeystrokeHUDController
    @ObservedObject var quietHours: FocusQuietHoursController
    @ObservedObject var localization: LocalizationSettings
    @State private var targeted = false
    @State private var tabSlideForward = true
    @State private var tabDragPosition: CGFloat?
    @State private var lastDragTab: ActivityTab?
    @State private var measuredTopHeight: CGFloat = 0
    @State private var measuredBodyHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let levels: MusicLevels
    let panelWidth: CGFloat
    let pinTray: () -> Void
    let onCloseHost: (() -> Void)?
    let isAppsDockOpen: Bool
    let onToggleAppsDock: (() -> Void)?
    let onIdealHeightChange: ((CGFloat) -> Void)?
    init(
        model: ActivityModel,
        levels: MusicLevels,
        panelWidth: CGFloat = 342,
        isAppsDockOpen: Bool = false,
        pinTray: @escaping () -> Void,
        onCloseHost: (() -> Void)? = nil,
        onToggleAppsDock: (() -> Void)? = nil,
        onIdealHeightChange: ((CGFloat) -> Void)? = nil
    ) {
        self.pinTray = pinTray
        self.onCloseHost = onCloseHost
        self.isAppsDockOpen = isAppsDockOpen
        self.onToggleAppsDock = onToggleAppsDock
        self.onIdealHeightChange = onIdealHeightChange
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
        systemStats = model.systemStats
        keepAwake = model.keepAwake
        volumes = model.volumes
        meetingKit = model.meetingKit
        focusTimer = model.focusTimer
        cleaningLock = model.cleaningLock
        teleprompter = model.teleprompter
        cameraMirror = model.cameraMirror
        terminal = model.terminal
        keystrokeHUD = model.keystrokeHUD
        quietHours = model.quietHours
        localization = model.localization
    }

    private var showingLyrics: Bool {
        model.selectedTab == .music && model.lyricsEnabled && lyrics.isPanelOpen && media.currentPlatformTheme == nil
    }

    private var drawerAnimation: Animation? {
        reduceMotion ? nil : .timingCurve(0.22, 0.75, 0.24, 1, duration: 0.36)
    }

    private var tabSlideAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.40, dampingFraction: 0.84)
    }

    private var panelCornerRadius: CGFloat { showingLyrics ? 26 : 22 }

    private var tabTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: tabSlideForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: tabSlideForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    private func switchTab(to tab: ActivityTab) {
        guard model.selectedTab != tab else { return }
        let tabs = availableTabs
        let oldIndex = tabs.firstIndex(of: model.selectedTab) ?? 0
        let newIndex = tabs.firstIndex(of: tab) ?? 0
        tabSlideForward = newIndex >= oldIndex
        model.haptics.perform(.alignment)
        withAnimation(tabSlideAnimation) {
            model.selectTab(tab)
        }
    }

    private func reportIdealHeight() {
        let total = measuredTopHeight + measuredBodyHeight + 22
        guard total > 40 else { return }
        onIdealHeightChange?(total)
    }

    private func ensureValidSelectedTab() {
        let tabs = availableTabs
        if !media.state.isPlaying && !media.state.hasMedia && tabs.contains(.fileTray) && model.selectedTab == .music {
            model.selectTab(.fileTray)
            return
        }
        guard !tabs.contains(model.selectedTab) else { return }
        if media.state.isPlaying && media.state.hasMedia && tabs.contains(.music) {
            model.selectTab(.music)
        } else if tabs.contains(.fileTray) {
            model.selectTab(.fileTray)
        } else if let first = tabs.first {
            model.selectTab(first)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                Text(model.showBattery ? "Battery" : "Dynamic Pill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                HeaderIconButton(
                    symbol: meetingKit.isMicMuted ? "mic.slash.fill" : "mic.fill",
                    baseTint: meetingKit.isMicMuted ? PremiumPalette.rose : (meetingKit.isMicActive ? PremiumPalette.amber : PremiumPalette.inkPrimary.opacity(0.84)),
                    hoverTint: meetingKit.isMicMuted ? PremiumPalette.rose : (meetingKit.isMicActive ? PremiumPalette.amber : PremiumPalette.pearl),
                    isActive: meetingKit.isMicMuted || meetingKit.isMicActive,
                    rotateOnHover: false,
                    help: meetingKit.isMicMuted ? "Unmute Microphones" : "Mute All Microphones"
                ) {
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                    _ = meetingKit.toggleMicMute()
                }
                HeaderIconButton(
                    symbol: meetingKit.isCameraActive ? "video.fill" : "video.slash",
                    baseTint: meetingKit.isCameraActive ? PremiumPalette.sage : PremiumPalette.inkSecondary,
                    hoverTint: meetingKit.isCameraActive ? PremiumPalette.sage : PremiumPalette.pearl,
                    isActive: meetingKit.isCameraActive,
                    rotateOnHover: false,
                    help: meetingKit.cameraStatusTooltip
                ) {
                    meetingKit.openCameraPrivacySettings()
                }
                if let onToggleAppsDock {
                    HeaderIconButton(
                        symbol: "square.grid.2x2.fill",
                        baseTint: isAppsDockOpen ? PremiumPalette.slateBlue : PremiumPalette.inkPrimary.opacity(0.84),
                        hoverTint: PremiumPalette.slateBlue,
                        isActive: isAppsDockOpen,
                        rotateOnHover: false,
                        help: isAppsDockOpen ? "Close Pinned Apps Dock" : "Open Pinned Apps Dock"
                    ) {
                        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                        onToggleAppsDock()
                    }
                }
                HeaderIconButton(
                    symbol: "magnifyingglass",
                    baseTint: PremiumPalette.inkPrimary.opacity(0.84),
                    hoverTint: PremiumPalette.pearl,
                    isActive: false,
                    rotateOnHover: false,
                    help: "Quick Actions (⌃⌥K)"
                ) {
                    model.showSettings = false
                    onCloseHost?()
                    model.onOpenCommandPalette?()
                }
                HeaderIconButton(
                    symbol: model.showBattery ? "xmark" : "ellipsis",
                    baseTint: PremiumPalette.inkPrimary.opacity(0.84),
                    hoverTint: PremiumPalette.pearl,
                    isActive: model.hasAvailableUpdate && !model.showBattery,
                    badgeColor: (model.hasAvailableUpdate && !model.showBattery) ? PremiumPalette.sage : nil,
                    rotateOnHover: !model.showBattery,
                    help: model.showBattery ? "Back to Live Activities" : "Open Settings"
                ) {
                    if model.showBattery {
                        withAnimation(drawerAnimation) {
                            model.showBattery = false
                        }
                        return
                    }
                    model.showSettings = false
                    onCloseHost?()
                    SettingsWindow.shared.show(model)
                }
                HeaderIconButton(
                    symbol: "power",
                    baseTint: PremiumPalette.inkSecondary,
                    hoverTint: PremiumPalette.rose,
                    isActive: false,
                    rotateOnHover: false,
                    help: "Quit Dynamic Pill"
                ) {
                    if let quit = model.onRequestQuit {
                        quit()
                    } else {
                        NSApp.terminate(nil)
                    }
                }
            }
            .padding(.bottom, 8)

            if !(model.showBattery && battery.hasBattery) {
                if updater.shouldShowBanner {
                    UpdateBannerSection(updater: updater)
                        .padding(.bottom, 8)
                        .transition(.opacity)
                }

                if !liveActivityChips.isEmpty {
                    liveActivitiesStrip
                        .padding(.bottom, 7)
                        .transition(.opacity)
                }

                tabBar
                    .padding(.bottom, 8)
            }
            }
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelTopHeightKey.self, value: geo.size.height)
                }
            )

            if model.showBattery && battery.hasBattery {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        GalaxyBatteryRow(buds: model.buds)
                        BatteryControlSection(battery: battery)
                    }
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: PanelBodyHeightKey.self, value: geo.size.height)
                        }
                    )
                }
                .transition(.opacity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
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
                            FileSection(
                                model: model,
                                trayManager: model.tray,
                                airDrop: model.airDrop,
                                receipts: receipts,
                                clipboard: model.clipboard,
                                snippets: model.snippets,
                                targeted: targeted,
                                pinTray: pinTray
                            )
                                .padding(11)
                                .background { tabCardBackground }
                                .id("tab-fileTray")
                                .transition(tabTransition)

                        case .clock:
                            ClockSection(clock: model.clock, controls: model.clockControls)
                                .padding(11)
                                .background { tabCardBackground }
                                .id("tab-clock")
                                .transition(tabTransition)

                        case .tools:
                            ToolsTabView(model: model)
                                .padding(10)
                                .background { tabCardBackground }
                                .id("tab-tools")
                                .transition(tabTransition)
                        }
                    }
                    .clipped()

                    if !media.state.isPlaying && !media.state.hasMedia {
                        idleQuickHub
                            .padding(.top, 7)
                            .transition(.opacity)
                    }
                    }
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: PanelBodyHeightKey.self, value: geo.size.height)
                        }
                    )
                }
            }
        }
        .onPreferenceChange(PanelTopHeightKey.self) { height in
            guard height > 0, abs(height - measuredTopHeight) > 0.5 else { return }
            measuredTopHeight = height
            reportIdealHeight()
        }
        .onPreferenceChange(PanelBodyHeightKey.self) { height in
            guard height > 0, abs(height - measuredBodyHeight) > 0.5 else { return }
            measuredBodyHeight = height
            reportIdealHeight()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(width: panelWidth)
        .background {
            FrostedSurface(
                tint: model.selectedTab == .music && !model.showBattery && media.state.artwork != nil ? media.state.accentColor : nil,
                cornerRadius: panelCornerRadius
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(PremiumPalette.pearl.opacity(0.65), lineWidth: 1.25).allowsHitTesting(false)
            }
        }
        .onAppear { ensureValidSelectedTab() }
        .onChange(of: availableTabs) { _, _ in ensureValidSelectedTab() }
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

    private struct LiveActivityChip: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let color: Color
        let isSelected: Bool
        let action: () -> Void
    }

    private var liveActivityChips: [LiveActivityChip] {
        var chips: [LiveActivityChip] = []

        for other in media.switcherPlayers where other.hasMedia {
            let appName = media.playerName(other.sourceBundleID)
            let otherTheme = MediaPlatformTheme.detect(
                bundleID: other.sourceBundleID,
                appName: appName,
                title: other.title,
                artist: other.artist,
                album: other.album,
                host: model.media.activeHosts[other.sourceBundleID]
            )
            let label = otherTheme?.displayName ?? appName
            let chipColor: Color = other.isPlaying
                ? (otherTheme.map { PremiumPalette.calmAccent(from: $0.primaryColor) } ?? PremiumPalette.sage)
                : PremiumPalette.inkTertiary
            chips.append(LiveActivityChip(
                id: "other.\(other.sourceBundleID)",
                symbol: otherTheme?.symbol ?? (other.isPlaying ? "play.circle.fill" : "pause.circle"),
                title: label,
                color: chipColor,
                isSelected: false,
                action: {
                    model.media.selectPlayerSession(other.sourceBundleID)
                    switchTab(to: .music)
                }
            ))
        }

        if let timer = model.clock.current {
            chips.append(LiveActivityChip(
                id: "clock.live",
                symbol: "timer",
                title: timer.text,
                color: PremiumPalette.amber,
                isSelected: model.selectedTab == .clock,
                action: { switchTab(to: .clock) }
            ))
        }

        if !tray.items.isEmpty || airDrop.status != nil {
            let title = airDrop.status != nil ? "AirDrop" : "\(tray.items.count) \(tray.items.count == 1 ? "file" : "files")"
            chips.append(LiveActivityChip(
                id: "tray.live",
                symbol: "tray.and.arrow.down.fill",
                title: title,
                color: PremiumPalette.slateBlue,
                isSelected: model.selectedTab == .fileTray,
                action: { switchTab(to: .fileTray) }
            ))
        }

        if let vol = volumes.latestAlert {
            chips.append(LiveActivityChip(
                id: "volume.eject",
                symbol: "eject.fill",
                title: "Eject \(vol.name)",
                color: PremiumPalette.slateBlue,
                isSelected: false,
                action: { volumes.eject(vol) }
            ))
        }

        if let download = receipts.latestDownload {
            chips.append(LiveActivityChip(
                id: "download.reveal",
                symbol: "arrow.down.circle.fill",
                title: download.lastPathComponent,
                color: PremiumPalette.sage,
                isSelected: false,
                action: { receipts.revealLatestDownload() }
            ))
        }

        if meetingKit.isMicActive || meetingKit.isMicMuted {
            chips.append(LiveActivityChip(
                id: "meeting.mic",
                symbol: meetingKit.isMicMuted ? "mic.slash.fill" : "mic.fill",
                title: meetingKit.isMicMuted ? "Muted" : "Mic Live",
                color: meetingKit.isMicMuted ? PremiumPalette.rose : PremiumPalette.amber,
                isSelected: meetingKit.isMicMuted,
                action: { _ = meetingKit.toggleMicMute() }
            ))
        }

        return chips
    }

    private var idleQuickHub: some View {
        HStack(spacing: 5) {
            quickHubPill("Music", symbol: "music.note") {
                model.media.openPlayer(PlaybackDeck.music)
            }
            quickHubPill("Spotify", symbol: "play.circle") {
                model.media.openPlayer(PlaybackDeck.spotify)
            }
            quickHubPill("Color", symbol: "eyedropper") {
                model.pickColor()
            }
            quickHubPill(meetingKit.isMicMuted ? "Unmute" : "Mic", symbol: meetingKit.isMicMuted ? "mic.slash.fill" : "mic.fill", active: meetingKit.isMicMuted) {
                _ = meetingKit.toggleMicMute()
            }
            quickHubPill(keepAwake.isActive ? "Awake On" : "Awake", symbol: keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer", active: keepAwake.isActive) {
                keepAwake.toggle()
            }
        }
    }

    private func quickHubPill(_ title: String, symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? PremiumPalette.pearl : PremiumPalette.inkPrimary.opacity(0.76))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(active ? PremiumPalette.cardElevated : PremiumPalette.cardRecessed)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(active ? PremiumPalette.pearl.opacity(0.32) : PremiumPalette.cardStroke, lineWidth: 0.55)
                    )
            )
        }
        .buttonStyle(PressStyle())
        .focusEffectDisabled()
    }

    private var liveActivitiesStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(liveActivityChips) { chip in
                    Button(action: chip.action) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(chip.color)
                                .frame(width: 5.5, height: 5.5)
                            Image(systemName: chip.symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(chip.color)
                            Text(chip.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(chip.isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkPrimary.opacity(0.82))
                                .lineLimit(1)
                                .frame(maxWidth: 112, alignment: .leading)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(chip.isSelected ? chip.color.opacity(0.16) : PremiumPalette.cardRecessed)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(chip.isSelected ? chip.color.opacity(0.42) : PremiumPalette.cardStroke, lineWidth: 0.55)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .accessibilityLabel(chip.title)
                }
            }
        }
    }

    private var tabCardBackground: some View {
        ObsidianCardSurface(cornerRadius: 22)
    }

    private var availableTabs: [ActivityTab] {
        var configured = model.workspace.orderedEnabledTabModules()
            .compactMap { ActivityTab(moduleID: $0) }
            .filter { $0 != .clock || model.clock.current != nil }
        if configured.isEmpty {
            configured = [.music, .fileTray]
        }
        if !configured.contains(.tools) {
            configured.append(.tools)
        }
        return configured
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
                // Elevated pearl-glass titanium active thumb.
                Capsule(style: .continuous)
                    .fill(tabDragPosition != nil ? Color.white.opacity(0.115) : PremiumPalette.cardElevated)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(tabDragPosition != nil ? 0.24 : 0.16), lineWidth: 0.6)
                    )
                    .frame(width: segmentWidth, height: max(geo.size.height - inset * 2, 1))
                    .offset(x: thumbX)
                    .scaleEffect(x: tabDragPosition != nil ? 1.02 : 1.0, y: tabDragPosition != nil ? 1.03 : 1.0)
                    .animation(tabDragPosition == nil ? tabSlideAnimation : nil, value: restingX)
                    .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: tabDragPosition != nil)

                HStack(spacing: 0) {
                    ForEach(tabs) { tab in
                        let isSelected = previewTab == tab
                        Button {
                            switchTab(to: tab)
                        } label: {
                            HStack(spacing: tabs.count > 3 ? 3.5 : 5) {
                                Image(systemName: tab.symbol)
                                    .font(.system(size: tabs.count > 3 ? 10 : 10.5, weight: .semibold))
                                Text(tab == .music ? media.activeTabLabel : (tab == .tools ? localization.tr("Tools") : localization.tr(tab.title)))
                                    .font(.system(size: tabs.count > 3 ? 10.5 : 11.5, weight: isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                if let dotColor = tabIndicatorColor(for: tab), !isSelected {
                                    Circle()
                                        .fill(dotColor)
                                        .frame(width: 4.5, height: 4.5)
                                }
                            }
                            .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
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
        .frame(height: 28)
        .background {
            Capsule(style: .continuous)
                .fill(PremiumPalette.cardRecessed)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55)
                )
        }
    }

    private func tabIndicatorColor(for tab: ActivityTab) -> Color? {
        switch tab {
        case .music:
            return media.state.isPlaying && media.state.hasMedia
                ? PremiumPalette.calmAccent(from: media.state.accentColor)
                : nil
        case .fileTray:
            return (!tray.items.isEmpty || airDrop.status != nil) ? PremiumPalette.slateBlue : nil
        case .clock:
            return model.clock.current != nil ? PremiumPalette.amber : nil
        case .tools:
            if cleaningLock.isLocked { return PremiumPalette.rose }
            if cameraMirror.isOpen { return PremiumPalette.sage }
            if focusTimer.isRunning || quietHours.manualQuietMode { return PremiumPalette.amber }
            if teleprompter.isVisible || terminal.isRunning || keystrokeHUD.isEnabled { return PremiumPalette.slateBlue }
            return nil
        }
    }

    private var separator: some View {
        Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.6).padding(.vertical, 14)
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
                        .foregroundStyle(PremiumPalette.sage)
                    Text("Update available: v\(release.version.description)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    if !release.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(showNotes ? "Hide Notes" : "Notes") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showNotes.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    }
                }
                if showNotes {
                    ScrollView {
                        Text(release.releaseNotes)
                            .font(.system(size: 11))
                            .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.82))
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
                        .tint(PremiumPalette.sage)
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
                    .foregroundStyle(PremiumPalette.inkSecondary)
                }

            case .downloading(let release, let progress):
                HStack(spacing: 8) {
                    Text("Downloading v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                ProgressView(value: progress)
                    .tint(PremiumPalette.sage)

            case .verifying(let release):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Verifying v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }

            case .installing(let release):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Installing v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }

            case .readyInFinder(let release, let url):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(PremiumPalette.sage)
                    Text("v\(release.version.description) verified & saved")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                }
                HStack(spacing: 8) {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PremiumPalette.sage)
                    .controlSize(.small)
                    Spacer()
                    Button("Dismiss") {
                        updater.dismissReadyInFinder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                }

            case .idle, .checking, .upToDate, .error:
                EmptyView()
            }
        }
        .padding(10)
        .background { ObsidianCardSurface(cornerRadius: 14) }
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
            .foregroundStyle(PremiumPalette.inkSecondary)

            Divider().overlay(PremiumPalette.cardStroke)

            VStack(alignment: .leading, spacing: 6) {
                Text("Energy Mode")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkSecondary)

                ForEach(visibleModes, id: \.self) { mode in
                    let active = battery.energyMode == mode
                    Button {
                        battery.setEnergyMode(mode)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(active ? PremiumPalette.obsidianBottom : PremiumPalette.inkPrimary)
                                .frame(width: 24, height: 24)
                                .background(active ? PremiumPalette.pearl : PremiumPalette.cardElevated, in: Circle())
                                .overlay(Circle().strokeBorder(active ? Color.clear : PremiumPalette.cardStroke, lineWidth: 0.55))
                            Text(mode.title)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? PremiumPalette.inkPrimary : PremiumPalette.inkPrimary.opacity(0.80))
                            Spacer()
                            if active {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(PremiumPalette.pearl)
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
                    .foregroundStyle(PremiumPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().overlay(PremiumPalette.cardStroke)

            if battery.significantEnergyApps.isEmpty {
                Text("No Apps Using Significant Energy")
                    .font(.system(size: 11.5))
                    .foregroundStyle(PremiumPalette.inkTertiary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Using Significant Energy")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    ForEach(battery.significantEnergyApps) { app in
                        HStack {
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text("\(Int(app.cpuPercent.rounded()))% CPU")
                                .monospacedDigit()
                                .foregroundStyle(PremiumPalette.inkSecondary)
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
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.9))
                .padding(.top, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
        .padding(12)
        .background { ObsidianCardSurface(cornerRadius: 18) }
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
                        .background {
                            ZStack {
                                RoundedRectangle(cornerRadius: 19, style: .continuous)
                                    .fill(PremiumPalette.obsidianTop.opacity(0.94))
                                ObsidianCardSurface(cornerRadius: 19)
                            }
                        }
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
                    HStack(spacing: 10) {
                        if let platform = mediaController.currentPlatformTheme {
                            let calmPrimary = PremiumPalette.calmAccent(from: platform.primaryColor)
                            let calmSecondary = PremiumPalette.calmAccent(from: platform.secondaryColor)
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [calmPrimary.opacity(0.85), calmSecondary.opacity(0.72)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Image(systemName: platform.symbol)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(PremiumPalette.inkPrimary)
                            }
                            .frame(width: 46, height: 46)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(PremiumPalette.pearl.opacity(0.24), lineWidth: 0.55)
                            )
                        } else {
                            PlayerCover(animator: mediaController.cover)
                                .scaleEffect(46.0 / 55.0)
                                .frame(width: 46, height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .strokeBorder(PremiumPalette.pearl.opacity(0.18), lineWidth: 0.55)
                                        .allowsHitTesting(false)
                                )
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                RollingTrackTitle(
                                    text: state.hasMedia ? state.title : mediaController.musicAccessDenied ? "Allow Music access" : "Not Playing",
                                    hovered: isHoveringHeader,
                                    reduceMotion: reduceMotion
                                )
                                if let platform = mediaController.currentPlatformTheme {
                                    let calmPrimary = PremiumPalette.calmAccent(from: platform.primaryColor)
                                    let calmSecondary = PremiumPalette.calmAccent(from: platform.secondaryColor)
                                    HStack(spacing: 3) {
                                        Image(systemName: platform.symbol)
                                            .font(.system(size: 8.5, weight: .bold))
                                        Text(platform.displayName)
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    .foregroundStyle(PremiumPalette.inkPrimary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        LinearGradient(
                                            colors: [calmPrimary.opacity(0.45), calmSecondary.opacity(0.32)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        ),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(calmPrimary.opacity(0.45), lineWidth: 0.55)
                                    )
                                    .fixedSize()
                                }
                            }
                            if !(mediaController.musicAccessDenied && !state.hasMedia) {
                                Text(mediaSubtitle)
                                    .font(.system(size: 11.5)).foregroundStyle(PremiumPalette.inkSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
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
                    .foregroundStyle(PremiumPalette.inkSecondary)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                }
                if let platform = mediaController.currentPlatformTheme {
                    let calmPrimary = PremiumPalette.calmAccent(from: platform.primaryColor)
                    HStack(spacing: 4) {
                        Text("Speed")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                            .fixedSize()
                        Spacer(minLength: 4)
                        ForEach(MediaPlatformTheme.supportedSpeeds, id: \.self) { rate in
                            let selected = abs(mediaController.playbackSpeed - rate) < 0.01
                            let label: String = {
                                if rate == 0.5 { return "0.5×" }
                                if rate == 1.0 { return "1×" }
                                if rate == 1.25 { return "1.25×" }
                                if rate == 1.5 { return "1.5×" }
                                if rate == 2.0 { return "2×" }
                                return String(format: "%.2g×", rate)
                            }()
                            Button {
                                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                                mediaController.setPlaybackSpeed(rate)
                            } label: {
                                Text(label)
                                    .font(.system(size: 10.5, weight: selected ? .bold : .medium, design: .rounded))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .foregroundStyle(selected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(selected ? calmPrimary.opacity(0.32) : PremiumPalette.cardRecessed)
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(selected ? calmPrimary.opacity(0.55) : PremiumPalette.cardStroke, lineWidth: 0.55)
                                            )
                                    )
                            }
                            .buttonStyle(PressStyle())
                            .focusEffectDisabled()
                        }
                    }
                    .padding(.top, 1)
                }
                ZStack {
                    // Keep the 5 transport buttons dead-centered inside the card.
                    HStack(spacing: preview ? 36 : (lyricsEnabled && mediaController.currentPlatformTheme == nil ? 10 : 16)) {
                        controlButton(systemName: "backward.fill", size: preview ? 21 : 13.5) {
                            mediaController.previousTrack()
                        }.help("Previous track")
                        if !preview {
                            controlButton(systemName: "gobackward.10", size: 13.5) { mediaController.skipBackward(10) }
                        }
                        controlButton(systemName: state.isPlaying ? "pause.fill" : "play.fill", size: 16.5, isPrimary: true) {
                            mediaController.togglePlayPause()
                        }.accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                        if !preview {
                            controlButton(systemName: "goforward.10", size: 13.5) { mediaController.skipForward(10) }
                        }
                        controlButton(systemName: "forward.fill", size: preview ? 21 : 13.5) {
                            mediaController.nextTrack()
                        }.help("Next track")
                    }
                    if !preview && mediaController.currentPlatformTheme == nil {
                        HStack {
                            FavoriteTrackButton(
                                isFavorited: mediaController.isCurrentTrackFavorited,
                                sourceName: state.sourceAppName
                            ) {
                                mediaController.toggleFavorite()
                            }
                            Spacer()
                            if lyricsEnabled {
                                lyricsButton
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .disabled(mediaController.sendingToggle)
            }
            if let message = mediaController.toggleHint {
                Text(message).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if !state.hasMedia && !preview {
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
            let radius: CGFloat = preview ? 26 : 22
            let cardTint = mediaController.currentPlatformTheme?.primaryColor ?? (state.artwork != nil ? state.accentColor : nil)
            ZStack {
                if !mediaController.otherPlayers.isEmpty {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(PremiumPalette.obsidianTop.opacity(0.95))
                }
                ObsidianCardSurface(
                    tint: cardTint,
                    elevated: !mediaController.otherPlayers.isEmpty,
                    cornerRadius: radius
                )
            }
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
                Image(systemName: "arrow.up.right").font(.system(size: 9)).foregroundStyle(PremiumPalette.inkTertiary)
            }
            .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.90))
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(PremiumPalette.cardRecessed, in: Capsule())
            .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Open " + name)
    }

    private var scrubberBar: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !state.isPlaying || reduceMotion)) { timeline in
            let wavePhase = timeline.date.timeIntervalSinceReferenceDate * 5.2
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let midY = geo.size.height * 0.5
                let progress = CGFloat(min(max(displayedProgress, 0), 1))
                let splitX = width * progress
                let amplitude: CGFloat = (state.isPlaying && !reduceMotion) ? (isHoveringScrubber || dragProgress != nil ? 3.2 : 2.6) : 0
                let thumbRadius: CGFloat = isHoveringScrubber || dragProgress != nil ? 5.0 : 4.0

                Canvas { context, _ in
                    // Remaining straight track line.
                    if splitX < width {
                        var remaining = Path()
                        remaining.move(to: CGPoint(x: splitX, y: midY))
                        remaining.addLine(to: CGPoint(x: width, y: midY))
                        context.stroke(
                            remaining,
                            with: .color(.white.opacity(0.16)),
                            style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                        )
                    }

                    // Moto-style continuous sinusoidal wave along elapsed segment.
                    if splitX > 0.5 {
                        var wave = Path()
                        let step: CGFloat = 1.5
                        let wavelength: Double = 16.0
                        var x: CGFloat = 0
                        while x <= splitX {
                            let y = midY + amplitude * CGFloat(sin((Double(x) / wavelength) * 2.0 * .pi - wavePhase))
                            if x == 0 {
                                wave.move(to: CGPoint(x: x, y: y))
                            } else {
                                wave.addLine(to: CGPoint(x: x, y: y))
                            }
                            x += step
                        }
                        if x - step < splitX {
                            let y = midY + amplitude * CGFloat(sin((Double(splitX) / wavelength) * 2.0 * .pi - wavePhase))
                            wave.addLine(to: CGPoint(x: splitX, y: y))
                        }
                        let strokeColor = state.accentColor == .clear ? PremiumPalette.pearl : PremiumPalette.calmAccent(from: state.accentColor)
                        context.stroke(
                            wave,
                            with: .color(strokeColor.opacity(0.92)),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Crisp pearl thumb dot at splitX.
                    let thumbY = midY + amplitude * CGFloat(sin((Double(splitX) / 16.0) * 2.0 * .pi - wavePhase))
                    let dotRect = CGRect(
                        x: splitX - thumbRadius,
                        y: thumbY - thumbRadius,
                        width: thumbRadius * 2,
                        height: thumbRadius * 2
                    )
                    context.fill(Path(ellipseIn: dotRect), with: .color(PremiumPalette.pearl))
                }
                .contentShape(Rectangle())
                .onHover { hovering in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.18)) {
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
        }
        .frame(height: 16)
    }

    @ViewBuilder
    private var lyricsButton: some View {
        if let lyrics {
            LyricsToggleButton(lyrics: lyrics, accentColor: state.accentColor, onToggle: onToggleLyrics)
        }
    }

    private func controlButton(systemName: String, size: CGFloat, isPrimary: Bool = false, action: @escaping () -> Void) -> some View {
        let side: CGFloat = isPrimary ? 34 : (preview ? 36 : 30)
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size, weight: isPrimary ? .semibold : .medium))
                .foregroundStyle(isPrimary ? PremiumPalette.obsidianBottom : PremiumPalette.inkPrimary.opacity(0.88))
                .frame(width: side, height: side)
                .background {
                    if isPrimary {
                        Circle().fill(PremiumPalette.pearl)
                    } else {
                        Circle()
                            .fill(PremiumPalette.cardRecessed)
                            .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                    }
                }
                .contentShape(Circle())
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
            Circle().stroke(PremiumPalette.amber.opacity(0.18), lineWidth: 3)
            Circle().trim(from: 0, to: fraction)
                .stroke(PremiumPalette.amber, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: fraction)
            Image(systemName: "timer")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(PremiumPalette.amber)
        }
        .frame(width: 40, height: 40)
        .padding(2) // Keep the entire 3-point stroke inside the compositing layer.
        .drawingGroup()
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

private struct FileSection: View {
    private enum SubTab: String, CaseIterable {
        case files
        case clipboard
    }

    let model: ActivityModel
    @ObservedObject var trayManager: DropTrayManager
    @ObservedObject var airDrop: AirDropController
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var clipboard: ClipboardHistoryManager
    @ObservedObject var snippets: SnippetsAndLauncherStore
    let targeted: Bool
    let pinTray: () -> Void
    @State private var activeSubTab: SubTab = .files
    @State private var convertStatus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            // Titanium sub-switcher header: Files (N) | Clipboard (N) + Paste + AirDrop
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    subTabButton(.files, label: "Files", count: trayManager.items.count)
                    subTabButton(.clipboard, label: "Clipboard", count: clipboard.entries.count)
                }
                .padding(2)
                .background(PremiumPalette.cardRecessed, in: Capsule())
                .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))

                Spacer(minLength: 2)

                Button {
                    pinTray()
                    trayManager.pasteFromClipboard()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Paste")
                    }
                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.88))
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(PremiumPalette.cardRecessed, in: Capsule())
                    .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                }
                .help("Paste file, image, or text from clipboard")

                Button {
                    airDrop.present(trayManager.items.map(\.url))
                } label: {
                    HStack(spacing: 3.5) {
                        if let status = airDrop.status {
                            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || status != .active)) { context in
                                TransferMark(status: status, phase: (context.date.timeIntervalSinceReferenceDate / 1.25).truncatingRemainder(dividingBy: 1), compact: true)
                            }
                        } else {
                            AirDropMark()
                        }
                        Text(trayManager.items.count > 1 ? "Send All" : "AirDrop")
                    }
                    .foregroundStyle(PremiumPalette.slateBlue)
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(PremiumPalette.slateBlue.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(PremiumPalette.slateBlue.opacity(0.32), lineWidth: 0.55))
                }
                .disabled(airDrop.isPresenting || trayManager.importing)
            }
            .font(.system(size: 10.5, weight: .semibold))
            .buttonStyle(PressStyle())

            if activeSubTab == .clipboard {
                clipboardView
                    .transition(.opacity)
            } else {
                filesView
                    .transition(.opacity)
            }

            if let convertStatus {
                Text(convertStatus)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PremiumPalette.slateBlue)
            } else if trayManager.importing {
                Text("Adding files…")
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            } else if let message = trayManager.notice {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            } else if let url = receipts.latest {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    HStack(spacing: 6) {
                        AirDropMark()
                        Text("Received \(url.lastPathComponent)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: "folder")
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.9))
            } else if let message = airDrop.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: activeSubTab)
        .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: trayManager.notice)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: trayManager.items)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: targeted)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: receipts.latest)
    }

    private func subTabButton(_ tab: SubTab, label: String, count: Int) -> some View {
        let selected = activeSubTab == tab
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80)) {
                activeSubTab = tab
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? PremiumPalette.obsidianBottom : PremiumPalette.slateBlue)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(selected ? PremiumPalette.pearl : PremiumPalette.slateBlue.opacity(0.16), in: Capsule())
                }
            }
            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? PremiumPalette.cardElevated : Color.clear)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(selected ? Color.white.opacity(0.14) : Color.clear, lineWidth: 0.55)
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    @ViewBuilder
    private var filesView: some View {
        if trayManager.items.isEmpty {
            VStack(spacing: 5) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(targeted ? PremiumPalette.pearl : PremiumPalette.inkSecondary)
                    .scaleEffect(targeted && !reduceMotion ? 1.14 : 1.0)
                Text(targeted ? "Release to stage files" : "Drop files here or on the notch")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(targeted ? PremiumPalette.pearl : PremiumPalette.inkPrimary.opacity(0.86))
                Text("Right-click any file to convert, zip, or create GIF")
                    .font(.system(size: 9.5))
                    .foregroundStyle(PremiumPalette.inkTertiary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(targeted ? PremiumPalette.slateBlue.opacity(0.10) : PremiumPalette.cardRecessed.opacity(0.65))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: targeted
                                ? [PremiumPalette.pearl.opacity(0.68), PremiumPalette.slateBlue.opacity(0.55)]
                                : [Color.white.opacity(0.16), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: targeted ? 1.25 : 0.9, dash: [5, 4])
                    )
            }
        } else {
            VStack(spacing: 6) {
                ForEach(trayManager.items) { item in
                    trayItemRow(item)
                }
                if trayManager.items.count > 1 {
                    HStack {
                        Spacer()
                        Button("Clear All") {
                            trayManager.clearAll()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .disabled(trayManager.importing)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private var clipboardView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                TextField("Search text, file, or OCR text…", text: $clipboard.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !clipboard.searchQuery.isEmpty {
                    Button { clipboard.searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(PremiumPalette.cardRecessed, in: Capsule())
            .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))

            HStack {
                HStack(spacing: 4) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(PremiumPalette.sage)
                    Text("Password-manager safe · RAM-only")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer()
                if !snippets.snippets.isEmpty {
                    Menu {
                        ForEach(snippets.snippets) { snippet in
                            Button {
                                _ = snippets.pasteSnippet(snippet)
                                model.haptics.perform(.generic)
                                model.showBriefNotice(
                                    "Copied · \(snippet.title)",
                                    symbol: "text.badge.plus",
                                    color: PremiumPalette.sage,
                                    seconds: 1.8
                                )
                            } label: {
                                Text(snippet.trigger.isEmpty ? snippet.title : "\(snippet.title) (\(snippet.trigger))")
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "text.badge.plus")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("Snippets")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(PremiumPalette.pearl)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if clipboard.entries.contains(where: { !$0.isPinned }) {
                    Button("Clear Unpinned") { clipboard.clearUnpinned() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.amber.opacity(0.92))
                }
                if !clipboard.entries.isEmpty {
                    Button("Clear All") { clipboard.clearAll() }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.rose.opacity(0.9))
                }
            }

            let items = clipboard.filteredEntries
            if items.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 15))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    Text(clipboard.searchQuery.isEmpty ? "Copy text, images, or files to capture." : "No matching clipboard entries.")
                        .font(.system(size: 11))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else {
                VStack(spacing: 5) {
                    ForEach(items.prefix(12)) { entry in
                        HStack(spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(PremiumPalette.slateBlue.opacity(0.13))
                                Image(systemName: entry.kind == .image ? "photo" : (entry.kind == .file ? "doc.fill" : "text.alignleft"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(PremiumPalette.slateBlue)
                            }
                            .frame(width: 26, height: 26)

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(entry.displayTitle)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.92))
                                    .lineLimit(1)
                                if let ocr = entry.ocrText, !ocr.isEmpty {
                                    HStack(spacing: 4) {
                                        Text("OCR")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(PremiumPalette.sage)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 0.5)
                                            .background(PremiumPalette.sage.opacity(0.14), in: Capsule())
                                        Text(ocr)
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(PremiumPalette.inkSecondary)
                                            .lineLimit(1)
                                    }
                                }
                            }

                            Spacer(minLength: 4)

                            if let ocr = entry.ocrText, !ocr.isEmpty {
                                Button("OCR") { clipboard.copyOCRText(entry) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .help("Copy recognized OCR text")
                            }
                            let transformSource: String? = (entry.kind == .text && !entry.text.isEmpty)
                                ? entry.text
                                : ((entry.ocrText?.isEmpty == false) ? entry.ocrText : nil)
                            if let sourceText = transformSource {
                                Menu {
                                    ForEach(ClipboardTransform.allCases) { transform in
                                        Button {
                                            if ClipboardTransforms.applyAndCopy(transform, to: sourceText) != nil {
                                                model.haptics.perform(.generic)
                                                model.showBriefNotice(
                                                    "Copied · \(transform.shortLabel)",
                                                    symbol: transform.symbol,
                                                    color: PremiumPalette.sage,
                                                    seconds: 1.8
                                                )
                                            } else {
                                                model.showBriefNotice(
                                                    "Invalid \(transform.shortLabel) input",
                                                    symbol: "exclamationmark.triangle.fill",
                                                    color: PremiumPalette.amber,
                                                    seconds: 2.0
                                                )
                                            }
                                        } label: {
                                            Label(transform.title, systemImage: transform.symbol)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "wand.and.stars")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(PremiumPalette.champagne)
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                                .help("Transform clipboard text")
                            }
                            Button { clipboard.togglePin(id: entry.id) } label: {
                                Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(entry.isPinned ? PremiumPalette.amber : PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help(entry.isPinned ? "Unpin entry" : "Pin entry")
                            Button { _ = clipboard.copyPlainText(id: entry.id) } label: {
                                Image(systemName: "doc.plaintext")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Copy as plain text")
                            Button { _ = clipboard.sendToFileTray(id: entry.id, tray: trayManager) } label: {
                                Image(systemName: "tray.and.arrow.down")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Send to File Tray")
                            Button("Copy") { clipboard.copyToClipboard(entry) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            Button { clipboard.remove(entry) } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(PremiumPalette.inkSecondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete entry")
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background { ObsidianCardSurface(cornerRadius: 10) }
                    }
                }
            }
        }
    }

    private func formattedFileSize(for url: URL) -> String {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let bytes = values.fileSize else { return "File" }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func trayItemRow(_ item: TrayItem) -> some View {
        HStack(spacing: 8) {
            Image(nsImage: trayManager.icon(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                .padding(3)
                .background(PremiumPalette.cardElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(item.fileName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(formattedFileSize(for: item.url))
                    .font(.system(size: 9.5))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                Button { airDrop.present([item.url]) } label: {
                    AirDropMark()
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.slateBlue)
                        .frame(width: 22, height: 22)
                        .background(PremiumPalette.slateBlue.opacity(0.13), in: Circle())
                        .overlay(Circle().strokeBorder(PremiumPalette.slateBlue.opacity(0.28), lineWidth: 0.55))
                }
                .buttonStyle(PressStyle())
                .disabled(airDrop.isPresenting)
                .help("AirDrop \(item.fileName)")

                Button { trayManager.reveal(item) } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.80))
                        .frame(width: 22, height: 22)
                        .background(PremiumPalette.cardRecessed, in: Circle())
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                }
                .buttonStyle(PressStyle())
                .help("Reveal in Finder")

                Button { trayManager.remove(item) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .frame(width: 22, height: 22)
                        .background(PremiumPalette.cardRecessed, in: Circle())
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                }
                .buttonStyle(PressStyle())
                .help("Remove from tray")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background { ObsidianCardSurface(cornerRadius: 12) }
        .onTapGesture(count: 2) {
            trayManager.open(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button("Open") { trayManager.open(item) }
            Button("Reveal in Finder") { trayManager.reveal(item) }
            Divider()
            let ext = item.url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "bmp"].contains(ext) {
                Menu("Convert Image") {
                    ForEach(QuickImageFormat.allCases) { format in
                        Button("Convert to \(format.title)") {
                            let dir = convertOutputDir()
                            runConvert("Converting to \(format.title)") {
                                try await FileQuickConvert.convertImage(at: item.url, to: format, in: dir)
                            }
                        }
                    }
                }
            }
            if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                Button("Convert Video → GIF") {
                    let dir = convertOutputDir()
                    runConvert("Creating GIF") {
                        try await FileQuickConvert.videoToGIF(at: item.url, in: dir)
                    }
                }
            }
            Button("Zip") {
                let dir = convertOutputDir()
                runConvert("Zipping") {
                    try await FileQuickConvert.zip(url: item.url, in: dir)
                }
            }
            if ext == "zip" {
                Button("Unzip") {
                    let dir = convertOutputDir()
                    runConvert("Unzipping") {
                        try await FileQuickConvert.unzip(url: item.url, in: dir)
                    }
                }
            }
            Divider()
            Button("Remove") { trayManager.remove(item) }
        }
    }

    private func convertOutputDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DynamicPillConvert", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func runConvert(_ label: String, work: @escaping () async throws -> URL) {
        convertStatus = "\(label)…"
        Task {
            do {
                let outURL = try await work()
                _ = trayManager.addFiles(urls: [outURL])
                convertStatus = "Added \(outURL.lastPathComponent)"
            } catch {
                convertStatus = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(3))
            convertStatus = nil
        }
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
                        .foregroundStyle(PremiumPalette.slateBlue)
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
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                .buttonStyle(PressStyle())

                Button {
                    trayManager.remove(item)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background { ObsidianCardSurface(cornerRadius: 14) }
        .onTapGesture(count: 2) {
            trayManager.open(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button("Open") { trayManager.open(item) }
            Button("Reveal in Finder") { trayManager.reveal(item) }
            Divider()
            let ext = item.url.pathExtension.lowercased()
            if ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "bmp"].contains(ext) {
                Menu("Convert Image") {
                    ForEach(QuickImageFormat.allCases) { format in
                        Button("Convert to \(format.title)") {
                            let dir = convertOutputDir()
                            runConvert("Converting to \(format.title)") {
                                try await FileQuickConvert.convertImage(at: item.url, to: format, in: dir)
                            }
                        }
                    }
                }
            }
            if ["mp4", "mov", "m4v", "webm"].contains(ext) {
                Button("Convert Video → GIF") {
                    let dir = convertOutputDir()
                    runConvert("Creating GIF") {
                        try await FileQuickConvert.videoToGIF(at: item.url, in: dir)
                    }
                }
            }
            Button("Zip") {
                let dir = convertOutputDir()
                runConvert("Zipping") {
                    try await FileQuickConvert.zip(url: item.url, in: dir)
                }
            }
            if ext == "zip" {
                Button("Unzip") {
                    let dir = convertOutputDir()
                    runConvert("Unzipping") {
                        try await FileQuickConvert.unzip(url: item.url, in: dir)
                    }
                }
            }
            Divider()
            Button("Remove") { trayManager.remove(item) }
        }
    }

}
private struct HeaderIconButton: View {
    let symbol: String
    let baseTint: Color
    let hoverTint: Color
    let isActive: Bool
    var badgeColor: Color? = nil
    let rotateOnHover: Bool
    let help: String
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = hovering ? hoverTint : baseTint
        let bgFill: Color = {
            if isActive {
                return baseTint.opacity(hovering ? 0.22 : 0.14)
            }
            if hovering {
                return hoverTint == PremiumPalette.pearl ? PremiumPalette.cardElevated : hoverTint.opacity(0.18)
            }
            return PremiumPalette.cardRecessed
        }()
        let borderColor: Color = {
            if isActive {
                return baseTint.opacity(hovering ? 0.45 : 0.34)
            }
            if hovering {
                return hoverTint.opacity(0.42)
            }
            return PremiumPalette.cardStroke
        }()
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(rotateOnHover && hovering && !reduceMotion ? 90 : 0))
                .frame(width: 26, height: 26)
                .background(bgFill, in: Circle())
                .overlay(
                    Circle().strokeBorder(borderColor, lineWidth: 0.55)
                )
                .overlay(alignment: .topTrailing) {
                    if let badgeColor {
                        Circle()
                            .fill(badgeColor)
                            .frame(width: 6, height: 6)
                            .offset(x: 1, y: -1)
                    }
                }
                .scaleEffect(hovering && !reduceMotion ? 1.07 : 1.0)
        }
        .buttonStyle(PressStyle())
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct FavoriteTrackButton: View {
    let isFavorited: Bool
    let sourceName: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            action()
        } label: {
            Image(systemName: isFavorited ? "heart.fill" : "heart")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isFavorited || hovering ? PremiumPalette.rose : PremiumPalette.inkSecondary)
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(
                        isFavorited
                            ? PremiumPalette.rose.opacity(0.16)
                            : (hovering ? PremiumPalette.rose.opacity(0.12) : PremiumPalette.cardRecessed)
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        isFavorited || hovering ? PremiumPalette.rose.opacity(0.42) : PremiumPalette.cardStroke,
                        lineWidth: 0.55
                    )
                )
                .scaleEffect(hovering && !reduceMotion ? 1.08 : 1.0)
        }
        .buttonStyle(PressStyle())
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.74), value: hovering)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.68), value: isFavorited)
        .help(isFavorited ? "Remove from Favorites" : (sourceName.isEmpty ? "Favorite Track" : "Favorite in \(sourceName)"))
        .accessibilityLabel(isFavorited ? "Remove Favorite" : "Favorite Track")
    }
}

private struct LyricsToggleButton: View {
    @ObservedObject var lyrics: LyricsController
    let accentColor: Color
    let onToggle: (() -> Void)?

    var body: some View {
        let calmAccent = PremiumPalette.calmAccent(from: accentColor)
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            onToggle?()
        } label: {
            Image(systemName: lyrics.isPanelOpen ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(lyrics.isPanelOpen ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                .frame(width: 28, height: 28)
                .background {
                    Circle()
                        .fill(lyrics.isPanelOpen ? calmAccent.opacity(0.28) : PremiumPalette.cardRecessed)
                        .overlay(
                            Circle().strokeBorder(
                                lyrics.isPanelOpen ? calmAccent.opacity(0.48) : PremiumPalette.cardStroke,
                                lineWidth: 0.55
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
                    .foregroundStyle(PremiumPalette.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(clock.current?.text ?? "No active timer")
                        .font(.system(size: 18, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text(statusSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer()
                if let current = clock.current, !current.stopwatch {
                    Button(current.paused ? "Resume" : "Pause") {
                        controls.perform(current.paused ? .resume : .pause, clock: clock)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PremiumPalette.amber)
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
                    .foregroundStyle(PremiumPalette.amber.opacity(0.9))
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

struct DetachedTabContent: View {
    let tab: ActivityTab
    @ObservedObject var model: ActivityModel
    @ObservedObject var localization: LocalizationSettings
    @ObservedObject var levels: MusicLevels
    let pinTray: () -> Void
    let onReattach: () -> Void
    @State private var targeted = false

    init(
        tab: ActivityTab,
        model: ActivityModel,
        levels: MusicLevels,
        pinTray: @escaping () -> Void,
        onReattach: @escaping () -> Void
    ) {
        self.tab = tab
        self.model = model
        self.localization = model.localization
        self.levels = levels
        self.pinTray = pinTray
        self.onReattach = onReattach
    }

    var body: some View {
        let headerTitle = tab == .music ? model.media.activeTabLabel : localization.tr(tab.title)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label(headerTitle, systemImage: tab.symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Re-attach") {
                    onReattach()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityLabel("Re-attach \(headerTitle) tab")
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
                    model: model,
                    trayManager: model.tray,
                    airDrop: model.airDrop,
                    receipts: model.receipts,
                    clipboard: model.clipboard,
                    snippets: model.snippets,
                    targeted: targeted,
                    pinTray: pinTray
                )
                .padding(14)
                .background(cardBackground)
            case .clock:
                ClockSection(clock: model.clock, controls: model.clockControls)
                    .padding(14)
                    .background(cardBackground)
            case .tools:
                ToolsTabView(model: model)
                    .padding(12)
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
        ObsidianCardSurface(cornerRadius: 20)
    }
}
