import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchOverlayHost: ActivityHost {
    let model: ActivityModel
    let levels: MusicLevels
    let powerLifecycle: SystemPowerLifecycle
    let liquidSplash = LiquidSplashOverlayController()
    private let underNotchWave = UnderNotchWaveformController()
    let notificationDropdown = NotificationDropdownOverlayController()
    let appsDock = PinnedAppsSideDockController()
    let revealState = ExpandedRevealState()
    private var lastHeadphoneShown: HeadphoneConnection?
    var capsulePanels: [UInt32: NotchCapsulePanel] = [:]
    var expandedPanel: NotchExpandedPanel?
    var expandedDisplayID: UInt32?
    private var cancellables = Set<AnyCancellable>()
    private var visualizerTimer: AnyCancellable?
    private var visualizerRate = 0
    private var pendingRevealTask: Task<Void, Never>?
    private var hoverOpenTask: Task<Void, Never>?
    private var hoverCloseTimer: Timer?
    private var hoverOutsideSince: TimeInterval?
    var reportedIdealHeight: CGFloat?
    var peekIdealSize: CGSize?
    var isPinnedByClick = false
    private var isPointerOverCapsule = false
    var isContextMenuOpen = false
    var stateMachine = NotchStateMachine()
    var outsideClickMonitor: Any?
    var panelClickMonitor: Any?
    var keyMonitor: Any?
    private var hoverCollapseTask: Task<Void, Never>?
    var isStarted = false
    var isFullscreenHidden = false
    var pendingEventTask: Task<Void, Never>?
    var pendingPauseNotifyTask: Task<Void, Never>?
    var playbackTransitionDetector = PlaybackTransitionDetector()
    var activePlaybackNotifyID: String?
    var lastEvent: BriefStatus?
    var lastNotifiedTrackTitle: String?
    var previousActivity: PillState?

    init(model: ActivityModel, levels: MusicLevels, powerLifecycle: SystemPowerLifecycle) {
        self.model = model
        self.levels = levels
        self.powerLifecycle = powerLifecycle
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        bindObservers()
        rebuildCapsules()
        syncVisualizerTimer()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        dismissEventPopup()
        pendingPauseNotifyTask?.cancel()
        pendingPauseNotifyTask = nil
        playbackTransitionDetector.reset()
        activePlaybackNotifyID = nil
        lastEvent = nil
        lastNotifiedTrackTitle = nil
        previousActivity = nil
        pendingRevealTask?.cancel()
        pendingRevealTask = nil
        cancelHoverTimers()
        isPinnedByClick = false
        stopVisualizerTimer()
        liquidSplash.cancel()
        underNotchWave.hide()
        notificationDropdown.hide()
        appsDock.hide()
        revealState.isAppsDockOpen = false
        lastHeadphoneShown = nil
        hidePanel()
        for panel in capsulePanels.values {
            panel.orderOut(nil)
        }
        capsulePanels.removeAll()
        cancellables.removeAll()
    }

    func primaryAnchor() -> ToolOverlayCoordinator.Anchor? {
        guard let targetDisplay = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: targetDisplay.id) else { return nil }
        let metrics = resolvedMetrics(for: targetDisplay)
        let rect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        return ToolOverlayCoordinator.Anchor(screen: screen, rect: rect)
    }

    func dismissForSnapOverlay() {
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        if stateMachine.phase != .closed || expandedPanel?.isVisible == true {
            hidePanel()
        }
    }

    func primaryAnchorScreen() -> NSScreen? {
        let displays = DisplayResolver.connectedDisplays()
        let resolved = DisplayResolver.resolve(
            displays: displays,
            selection: model.workspace.displaySelection,
            preferredID: model.workspace.preferredDisplayID
        )
        if let first = resolved.first, let screen = DisplayResolver.screen(for: first.id) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    func showPanel(tab: ActivityTab?) {
        showPanel(tab: tab, reason: .click)
    }

    func showPanel(tab: ActivityTab?, reason: NotchOpenReason) {
        dismissEventPopup()
        if let tab {
            model.selectTab(tab)
        }
        let targetDisplay = resolveTargetDisplay(for: expandedDisplayID)
        guard let targetDisplay else { return }
        expandedDisplayID = targetDisplay.id

        pendingRevealTask?.cancel()
        pendingRevealTask = nil
        hoverCollapseTask?.cancel()
        hoverCollapseTask = nil
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        if reason != .hover {
            isPinnedByClick = true
            stopHoverExitMonitor()
        }
        underNotchWave.hide()
        notificationDropdown.hide()

        let wasClosed = stateMachine.phase == .closed
        let wasPeeking = stateMachine.phase == .peeking
        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        stateMachine.open(reason: reason)
        let panel = ensureExpandedPanel()
        panel.allowKeyFocus = true
        model.media.panelVisible = true
        syncVisualizerTimer()

        if wasPeeking {
            reportedIdealHeight = nil
            withAnimation(NotchAnimationTokens.animation(NotchAnimationTokens.liquidMorph, reducedMotion: reducedMotion)) {
                revealState.phase = .expanded
                revealState.isRevealed = true
            }
            updateExpandedPanelFrame(panel: panel, on: targetDisplay, animated: true)
            panel.makeKeyAndOrderFront(nil)
            installPanelMonitors()
        } else if wasClosed,
           !reducedMotion,
           model.workspace.liquidRevealEnabled,
           reason == .click || reason == .knock || reason == .shortcut || reason == .hover,
           let theme = LiquidGlowTheme.forStyle(model.workspace.liquidGlowStyle),
           let screen = DisplayResolver.screen(for: targetDisplay.id) {
            revealState.phase = .expanded
            revealState.isRevealed = false
            liquidSplash.play(
                on: screen,
                capsuleRect: capsuleRect,
                cornerRadius: metrics.cornerRadius,
                theme: theme,
                reducedMotion: false
            )
            pendingRevealTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(LiquidRevealPhysics.islandRevealDelay))
                guard !Task.isCancelled, let self, self.stateMachine.isExpanded else { return }
                self.pendingRevealTask = nil
                self.revealState.phase = .expanded
                self.revealState.isRevealed = false
                self.updateExpandedPanelFrame(panel: panel, on: targetDisplay)
                panel.makeKeyAndOrderFront(nil)
                self.installPanelMonitors()
                withAnimation(NotchAnimationTokens.liquidMorph) {
                    self.revealState.isRevealed = true
                }
                if !self.isPinnedByClick && !self.isPointerOverCapsule {
                    self.startHoverExitMonitor()
                }
            }
        } else {
            revealState.phase = .expanded
            revealState.isRevealed = true
            updateExpandedPanelFrame(panel: panel, on: targetDisplay)
            panel.makeKeyAndOrderFront(nil)
            installPanelMonitors()
        }
    }

    func peekPanel(displayID: UInt32) {
        guard isStarted, !isFullscreenHidden, !powerLifecycle.isSuspended,
              stateMachine.phase == .closed else { return }
        dismissEventPopup()
        expandedDisplayID = displayID
        guard let targetDisplay = resolveTargetDisplay(for: displayID) else { return }

        pendingRevealTask?.cancel()
        pendingRevealTask = nil
        hoverCollapseTask?.cancel()
        hoverCollapseTask = nil
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        isPinnedByClick = false
        underNotchWave.hide()
        notificationDropdown.hide()

        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        stateMachine.peek(reason: .hover)
        let panel = ensureExpandedPanel()
        panel.allowKeyFocus = false
        model.media.panelVisible = true
        peekIdealSize = nil
        revealState.phase = .peeking
        syncVisualizerTimer()

        if !reducedMotion,
           model.workspace.liquidRevealEnabled,
           let theme = LiquidGlowTheme.forStyle(model.workspace.liquidGlowStyle),
           let screen = DisplayResolver.screen(for: targetDisplay.id) {
            revealState.isRevealed = false
            liquidSplash.play(
                on: screen,
                capsuleRect: capsuleRect,
                cornerRadius: metrics.cornerRadius,
                theme: theme,
                reducedMotion: false
            )
            pendingRevealTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(LiquidRevealPhysics.islandRevealDelay))
                guard !Task.isCancelled, let self, self.stateMachine.isPeeking else { return }
                self.pendingRevealTask = nil
                self.revealState.isRevealed = false
                self.updateExpandedPanelFrame(panel: panel, on: targetDisplay)
                panel.orderFrontRegardless()
                withAnimation(NotchAnimationTokens.animation(NotchAnimationTokens.closedToPeek, reducedMotion: false)) {
                    self.revealState.isRevealed = true
                }
                if !self.isPointerOverCapsule {
                    self.startHoverExitMonitor()
                }
            }
        } else {
            revealState.isRevealed = true
            updateExpandedPanelFrame(panel: panel, on: targetDisplay)
            panel.orderFrontRegardless()
            if !isPointerOverCapsule {
                startHoverExitMonitor()
            }
        }
    }

    func promotePeekToExpanded(tab: ActivityTab? = nil) {
        guard isStarted, stateMachine.isPeeking else {
            showPanel(tab: tab, reason: .click)
            return
        }
        showPanel(tab: tab, reason: .click)
    }

    func hidePanel() {
        hidePanel(animated: false)
    }

    private func hidePanel(animated: Bool) {
        pendingRevealTask?.cancel()
        pendingRevealTask = nil
        hoverCollapseTask?.cancel()
        hoverCollapseTask = nil
        cancelHoverTimers()
        isPinnedByClick = false
        stateMachine.close()

        let finalize: @MainActor () -> Void = { [weak self] in
            guard let self else { return }
            self.revealState.phase = .closed
            self.revealState.isRevealed = false
            self.revealState.isAppsDockOpen = false
            self.reportedIdealHeight = nil
            self.peekIdealSize = nil
            self.appsDock.hide()
            self.liquidSplash.cancel()
            self.expandedPanel?.allowKeyFocus = true
            self.expandedPanel?.orderOut(nil)
            self.model.media.panelVisible = false
            self.model.collapseSubpanels()
            self.removePanelMonitors()
            self.syncVisualizerTimer()
            self.syncUnderNotchWaveform()
            self.syncBluetoothAlert()
        }

        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reducedMotion && expandedPanel?.isVisible == true {
            withAnimation(NotchAnimationTokens.collapse) {
                revealState.isRevealed = false
            }
            hoverCollapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(NotchAnimationTokens.peekCollapseDuration))
                guard !Task.isCancelled, let self, self.stateMachine.phase == .closed else { return }
                self.hoverCollapseTask = nil
                finalize()
            }
        } else {
            finalize()
        }
    }

    func previewLiquidReveal() {
        guard let targetDisplay = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: targetDisplay.id) else { return }
        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        let theme = LiquidGlowTheme.forStyle(model.workspace.liquidGlowStyle) ?? .aqua()
        liquidSplash.play(
            on: screen,
            capsuleRect: capsuleRect,
            cornerRadius: metrics.cornerRadius,
            theme: theme,
            reducedMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }

    func togglePanel() {
        togglePanel(reason: .click)
    }

    func togglePanel(reason: NotchOpenReason) {
        if stateMachine.isPeeking {
            if reason == .click || reason == .knock || reason == .shortcut {
                promotePeekToExpanded(tab: nil)
                return
            }
            hidePanel()
            return
        }
        if stateMachine.isExpanded || expandedPanel?.isVisible == true {
            if reason == .click && !isPinnedByClick {
                // Clicking a hover-opened island pins it open instead of slamming it shut.
                isPinnedByClick = true
                stopHoverExitMonitor()
                return
            }
            hidePanel()
        } else {
            showPanel(tab: nil, reason: reason)
        }
    }

    func handleCapsuleHoverChanged(_ hovering: Bool, displayID: UInt32) {
        isPointerOverCapsule = hovering
        if hovering {
            stopHoverExitMonitor()
            guard !isContextMenuOpen, !model.windowDragSnap.isDraggingNearNotch, stateMachine.phase == .closed, !isFullscreenHidden, !powerLifecycle.isSuspended else { return }
            hoverOpenTask?.cancel()
            hoverOpenTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self,
                      self.isPointerOverCapsule,
                      !self.model.windowDragSnap.isDraggingNearNotch,
                      self.stateMachine.phase == .closed,
                      !self.isFullscreenHidden,
                      !self.powerLifecycle.isSuspended else { return }
                self.peekPanel(displayID: displayID)
            }
        } else {
            hoverOpenTask?.cancel()
            hoverOpenTask = nil
            if stateMachine.phase != .closed && !isPinnedByClick && pendingRevealTask == nil {
                startHoverExitMonitor()
            }
        }
    }

    private func startHoverExitMonitor() {
        guard hoverCloseTimer == nil else { return }
        hoverOutsideSince = nil
        hoverCloseTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkHoverExit()
            }
        }
    }

    func stopHoverExitMonitor() {
        hoverCloseTimer?.invalidate()
        hoverCloseTimer = nil
        hoverOutsideSince = nil
    }

    private func cancelHoverTimers() {
        hoverOpenTask?.cancel()
        hoverOpenTask = nil
        stopHoverExitMonitor()
    }

    private func checkHoverExit() {
        guard stateMachine.phase != .closed, !isPinnedByClick else {
            stopHoverExitMonitor()
            return
        }
        let mouse = NSEvent.mouseLocation
        let overCapsule = capsulePanels.values.contains { $0.frame.insetBy(dx: -6, dy: -4).contains(mouse) }
        let overPanel = expandedPanel?.frame.insetBy(dx: -6, dy: -6).contains(mouse) ?? false
        if overCapsule || overPanel {
            hoverOutsideSince = nil
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let since = hoverOutsideSince ?? now
        hoverOutsideSince = since
        if now - since >= 0.03 {
            hidePanel(animated: true)
        }
    }

    func handleKnock() {
        togglePanel(reason: .knock)
    }

    func toggleAppsDock() {
        guard stateMachine.isExpanded,
              let panel = expandedPanel,
              let display = resolveTargetDisplay(for: expandedDisplayID) else { return }
        if revealState.isAppsDockOpen {
            revealState.isAppsDockOpen = false
            appsDock.hide()
        } else {
            isPinnedByClick = true
            stopHoverExitMonitor()
            revealState.isAppsDockOpen = true
            appsDock.show(
                apps: model.snippets.pinnedApps,
                islandFrame: panel.frame,
                on: display,
                onLaunch: { [weak self] app in
                    self?.model.snippets.openApp(app)
                },
                onAddApps: { [weak self] in
                    guard let self else { return }
                    self.hidePanel()
                    SettingsWindow.shared.show(self.model, initialPane: .utilities)
                }
            )
        }
    }

    func handlePowerSuspended(_ suspended: Bool) {
        guard isStarted else { return }
        if suspended {
            dismissEventPopup()
            pendingPauseNotifyTask?.cancel()
            pendingPauseNotifyTask = nil
            playbackTransitionDetector.reset()
            activePlaybackNotifyID = nil
            pendingRevealTask?.cancel()
            pendingRevealTask = nil
            cancelHoverTimers()
            isPinnedByClick = false
            stopVisualizerTimer()
            liquidSplash.cancel()
            underNotchWave.hide()
            notificationDropdown.hide()
            appsDock.hide()
            revealState.isAppsDockOpen = false
            lastHeadphoneShown = nil
            hidePanel()
            for panel in capsulePanels.values { panel.orderOut(nil) }
        } else {
            rebuildCapsules()
            syncVisualizerTimer()
            syncUnderNotchWaveform()
            syncBluetoothAlert()
        }
    }

    private func bindObservers() {
        let nc = NotificationCenter.default
        model.$compact
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.handleEventPopup(state) }
            .store(in: &cancellables)
        model.media.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.handleMediaStateForPlaybackNotification(state) }
            .store(in: &cancellables)
        nc.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildCapsules() }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateFullscreenVisibility() }
            .store(in: &cancellables)

        model.workspace.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.rebuildCapsules()
                self.updateFullscreenVisibility()
                self.syncVisualizerTimer()
                if self.stateMachine.isExpanded,
                   let panel = self.expandedPanel,
                   let display = self.resolveTargetDisplay(for: self.expandedDisplayID) {
                    self.updateExpandedPanelFrame(panel: panel, on: display)
                }
            }
            .store(in: &cancellables)

        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.repositionCapsules()
                self?.syncVisualizerTimer()
                self?.syncBluetoothAlert()
            }
            .store(in: &cancellables)

        model.lyrics.$isPanelOpen
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.stateMachine.isExpanded,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
            }
            .store(in: &cancellables)

        model.lyrics.$phase
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.stateMachine.isExpanded,
                      self.model.lyrics.isPanelOpen,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
            }
            .store(in: &cancellables)

        model.$selectedTab
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.stateMachine.isExpanded,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
            }
            .store(in: &cancellables)

        model.$showBattery
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.stateMachine.isExpanded,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
            }
            .store(in: &cancellables)

        model.snippets.$pinnedApps
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] apps in
                guard let self, self.revealState.isAppsDockOpen,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.appsDock.update(apps: apps, islandFrame: panel.frame, on: display)
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncVisualizerTimer() }
            .store(in: &cancellables)

        model.globalAudioOutput.$isAudioOutputActive
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                guard let self else { return }
                if !active {
                    self.model.media.clearSynthesizedIfSilent()
                }
                self.syncVisualizerTimer()
                self.syncUnderNotchWaveform()
            }
            .store(in: &cancellables)
    }

    func syncVisualizerTimer() {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let musicPlaying = model.workspace.isEnabled(.music) && model.media.state.isPlaying && model.media.state.hasMedia
        let audioActive = model.globalAudioOutput.isAudioOutputActive
        let shouldRun = isStarted && !isFullscreenHidden && !powerLifecycle.isSuspended && !reduced && (audioActive || musicPlaying)
        syncUnderNotchWaveform()
        guard shouldRun else {
            stopVisualizerTimer()
            return
        }
        let rate = ProcessInfo.processInfo.isLowPowerModeEnabled ? 20 : 30
        guard visualizerTimer == nil || visualizerRate != rate else { return }
        stopVisualizerTimer(resetLevels: false)
        visualizerRate = rate
        visualizerTimer = Timer.publish(every: 1.0 / Double(rate), tolerance: 0.004, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                self.levels.tick(
                    self.model.media.state,
                    hovering: false,
                    tempo: self.model.media.musicActive ? self.model.media.tempo : 0
                )
                self.syncUnderNotchWaveform()
            }
    }

    func syncUnderNotchWaveform() {
        let audioActive = model.globalAudioOutput.isAudioOutputActive
        let shouldShow = isStarted
            && !isFullscreenHidden
            && !powerLifecycle.isSuspended
            && stateMachine.phase == .closed
            && model.compact.headphone == nil
            && model.workspace.underNotchWaveformEnabled
            && audioActive

        guard shouldShow, let targetDisplay = resolveTargetDisplay(for: expandedDisplayID) else {
            underNotchWave.hide()
            return
        }
        let accent: Color = {
            if model.media.state.isPlaying && model.media.state.hasMedia {
                return model.media.state.accentColor
            }
            if MediaPlatformTheme.isWhatsAppBundle(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "") {
                return Color(red: 0.145, green: 0.827, blue: 0.400)
            }
            return PremiumPalette.slateBlue
        }()
        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        underNotchWave.update(
            visible: true,
            display: targetDisplay,
            capsuleRect: capsuleRect,
            bars: levels.bars,
            accent: accent,
            isPlaying: true,
            onTap: { [weak self] in
                self?.expandedDisplayID = targetDisplay.id
                self?.showPanel(tab: .music, reason: .click)
            }
        )
    }

    private func stopVisualizerTimer(resetLevels: Bool = true) {
        visualizerTimer?.cancel()
        visualizerTimer = nil
        if resetLevels {
            levels.reset()
        }
    }
}
