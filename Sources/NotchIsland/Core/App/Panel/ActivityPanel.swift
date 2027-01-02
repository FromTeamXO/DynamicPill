import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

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
