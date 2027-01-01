import AppKit
import Combine
import os
import SwiftUI
import UniformTypeIdentifiers

@MainActor
protocol ActivityHost: AnyObject {
    func start()
    func stop()
    func showPanel(tab: ActivityTab?)
    func hidePanel()
    func togglePanel()
    func primaryAnchorScreen() -> NSScreen?
}

private final class NotchCapsulePanel: NSPanel {
    var onContextMenu: ((NSEvent) -> Void)?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        let isRightClick = event.type == .rightMouseDown
        let isControlLeftClick = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
        if isRightClick || isControlLeftClick {
            onContextMenu?(event)
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
private final class NotchMenuActionTarget: NSObject {
    private let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init()
    }

    @objc func invoke() {
        handler()
    }
}

private final class NotchExpandedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class ExpandedRevealState: ObservableObject {
    @Published var isRevealed = true
    @Published var isAppsDockOpen = false
}

@MainActor
final class NotchOverlayHost: ActivityHost {
    private let model: ActivityModel
    private let levels: MusicLevels
    private let powerLifecycle: SystemPowerLifecycle
    private let liquidSplash = LiquidSplashOverlayController()
    private let underNotchWave = UnderNotchWaveformController()
    private let bluetoothAlert = BluetoothAlertOverlayController()
    private let notificationDropdown = NotificationDropdownOverlayController()
    private let appsDock = PinnedAppsSideDockController()
    private let teleprompterOverlay = TeleprompterOverlayController()
    private let cameraMirrorOverlay = CameraMirrorOverlayController()
    private let keystrokeOverlay = KeystrokeHUDOverlayController()
    private let snapZoneOverlay = WindowSnapZoneOverlayController()
    private let revealState = ExpandedRevealState()
    private var lastHeadphoneShown: HeadphoneConnection?
    private var capsulePanels: [UInt32: NotchCapsulePanel] = [:]
    private var expandedPanel: NotchExpandedPanel?
    private var expandedDisplayID: UInt32?
    private var cancellables = Set<AnyCancellable>()
    private var visualizerTimer: AnyCancellable?
    private var visualizerRate = 0
    private var pendingRevealTask: Task<Void, Never>?
    private var hoverOpenTask: Task<Void, Never>?
    private var hoverCloseTimer: Timer?
    private var hoverOutsideSince: TimeInterval?
    private var reportedIdealHeight: CGFloat?
    private var isPinnedByClick = false
    private var isPointerOverCapsule = false
    private var isContextMenuOpen = false
    private var stateMachine = NotchStateMachine()
    private var outsideClickMonitor: Any?
    private var panelClickMonitor: Any?
    private var keyMonitor: Any?
    private var hoverCollapseTask: Task<Void, Never>?
    private var isStarted = false
    private var isFullscreenHidden = false
    private var pendingEventTask: Task<Void, Never>?
    private var lastEvent: BriefStatus?
    private var lastNotifiedTrackTitle: String?
    private var previousActivity: PillState?

    init(model: ActivityModel, levels: MusicLevels, powerLifecycle: SystemPowerLifecycle) {
        self.model = model
        self.levels = levels
        self.powerLifecycle = powerLifecycle
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        model.globalAudioOutput.start()
        bindObservers()
        rebuildCapsules()
        syncVisualizerTimer()
        syncTeleprompterOverlay()
        syncCameraMirrorOverlay()
        syncKeystrokeHUDOverlay()
        syncSnapZoneOverlay()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        dismissEventPopup()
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
        bluetoothAlert.hide()
        notificationDropdown.hide()
        appsDock.hide()
        teleprompterOverlay.hide()
        cameraMirrorOverlay.hide()
        keystrokeOverlay.hide()
        snapZoneOverlay.hide()
        model.cameraMirror.close()
        model.keystrokeHUD.stop()
        model.terminal.stop()
        model.systemPulse.stop()
        model.windowDragSnap.stop()
        model.globalAudioOutput.stop()
        model.developerAPI.stop()
        model.cleaningLock.unlock()
        revealState.isAppsDockOpen = false
        lastHeadphoneShown = nil
        hidePanel()
        for panel in capsulePanels.values {
            panel.orderOut(nil)
        }
        capsulePanels.removeAll()
        cancellables.removeAll()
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
        bluetoothAlert.hide()
        notificationDropdown.hide()

        let wasClosed = stateMachine.phase == .closed
        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        stateMachine.open(reason: reason)
        let panel = ensureExpandedPanel()
        model.media.panelVisible = true
        syncVisualizerTimer()

        if wasClosed,
           !reducedMotion,
           model.workspace.liquidRevealEnabled,
           reason == .click || reason == .knock || reason == .shortcut || reason == .hover,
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
                guard !Task.isCancelled, let self, self.stateMachine.isExpanded else { return }
                self.pendingRevealTask = nil
                self.revealState.isRevealed = false
                self.updateExpandedPanelFrame(panel: panel, on: targetDisplay)
                panel.makeKeyAndOrderFront(nil)
                self.installPanelMonitors()
                withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                    self.revealState.isRevealed = true
                }
                if !self.isPinnedByClick && !self.isPointerOverCapsule {
                    self.startHoverExitMonitor()
                }
            }
        } else {
            revealState.isRevealed = true
            updateExpandedPanelFrame(panel: panel, on: targetDisplay)
            panel.makeKeyAndOrderFront(nil)
            installPanelMonitors()
        }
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
            self.revealState.isRevealed = false
            self.revealState.isAppsDockOpen = false
            self.reportedIdealHeight = nil
            self.appsDock.hide()
            self.liquidSplash.cancel()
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
            withAnimation(.easeOut(duration: 0.11)) {
                revealState.isRevealed = false
            }
            hoverCollapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled, let self, !self.stateMachine.isExpanded else { return }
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

    private func handleCapsuleHoverChanged(_ hovering: Bool, displayID: UInt32) {
        isPointerOverCapsule = hovering
        if hovering {
            stopHoverExitMonitor()
            guard !isContextMenuOpen, !stateMachine.isExpanded, !isFullscreenHidden, !powerLifecycle.isSuspended else { return }
            hoverOpenTask?.cancel()
            hoverOpenTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self,
                      self.isPointerOverCapsule,
                      !self.stateMachine.isExpanded,
                      !self.isFullscreenHidden,
                      !self.powerLifecycle.isSuspended else { return }
                self.expandedDisplayID = displayID
                self.isPinnedByClick = false
                self.showPanel(tab: nil, reason: .hover)
            }
        } else {
            hoverOpenTask?.cancel()
            hoverOpenTask = nil
            if stateMachine.isExpanded && !isPinnedByClick && pendingRevealTask == nil {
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

    private func stopHoverExitMonitor() {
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
        guard stateMachine.isExpanded, !isPinnedByClick else {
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
            pendingRevealTask?.cancel()
            pendingRevealTask = nil
            cancelHoverTimers()
            isPinnedByClick = false
            stopVisualizerTimer()
            liquidSplash.cancel()
            underNotchWave.hide()
            bluetoothAlert.hide()
        notificationDropdown.hide()
            appsDock.hide()
            teleprompterOverlay.hide()
            cameraMirrorOverlay.hide()
            keystrokeOverlay.hide()
            snapZoneOverlay.hide()
            model.cameraMirror.close()
            model.keystrokeHUD.stop()
            model.terminal.stop()
            model.systemPulse.stop()
            model.windowDragSnap.stop()
            model.globalAudioOutput.stop()
            model.developerAPI.stop()
            model.cleaningLock.unlock()
            revealState.isAppsDockOpen = false
            lastHeadphoneShown = nil
            hidePanel()
            for panel in capsulePanels.values { panel.orderOut(nil) }
        } else {
            model.globalAudioOutput.start()
            rebuildCapsules()
            syncVisualizerTimer()
            syncUnderNotchWaveform()
            syncBluetoothAlert()
            syncTeleprompterOverlay()
            syncCameraMirrorOverlay()
            syncKeystrokeHUDOverlay()
            syncSnapZoneOverlay()
            if model.developerAPI.isEnabled {
                model.developerAPI.start()
            }
        }
    }

    private func bindObservers() {
        let nc = NotificationCenter.default
        model.$compact
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.handleEventPopup(state) }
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

        model.teleprompter.$isVisible
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$panelWidth
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$panelHeight
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$stealthFromScreenShare
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$selectedScriptID
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)

        model.cameraMirror.$isOpen
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCameraMirrorOverlay() }
            .store(in: &cancellables)
        model.cameraMirror.$permissionState
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCameraMirrorOverlay() }
            .store(in: &cancellables)
        model.cameraMirror.$errorMessage
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCameraMirrorOverlay() }
            .store(in: &cancellables)

        model.keystrokeHUD.$recentKeys
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncKeystrokeHUDOverlay() }
            .store(in: &cancellables)
        model.keystrokeHUD.$isEnabled
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncKeystrokeHUDOverlay() }
            .store(in: &cancellables)
        model.keystrokeHUD.$isSecureInputActive
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncKeystrokeHUDOverlay() }
            .store(in: &cancellables)

        model.windowDragSnap.$isDraggingNearNotch
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSnapZoneOverlay() }
            .store(in: &cancellables)
        model.windowDragSnap.$hoveredZone
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSnapZoneOverlay() }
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

    private func syncTeleprompterOverlay() {
        guard isStarted,
              !isFullscreenHidden,
              !powerLifecycle.isSuspended,
              model.teleprompter.isVisible,
              let targetDisplay = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: targetDisplay.id) else {
            teleprompterOverlay.hide()
            return
        }
        let metrics = resolvedMetrics(for: targetDisplay)
        let anchor = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        teleprompterOverlay.update(controller: model.teleprompter, on: screen, capsuleRect: anchor)
    }

    private func syncCameraMirrorOverlay() {
        guard isStarted,
              !isFullscreenHidden,
              !powerLifecycle.isSuspended,
              model.cameraMirror.isOpen,
              let targetDisplay = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: targetDisplay.id) else {
            cameraMirrorOverlay.hide()
            return
        }
        let metrics = resolvedMetrics(for: targetDisplay)
        let anchor = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        cameraMirrorOverlay.update(controller: model.cameraMirror, on: screen, capsuleRect: anchor)
    }

    private func syncKeystrokeHUDOverlay() {
        guard isStarted,
              !isFullscreenHidden,
              !powerLifecycle.isSuspended,
              model.keystrokeHUD.isEnabled,
              !model.keystrokeHUD.isSecureInputActive,
              !model.keystrokeHUD.recentKeys.isEmpty,
              let targetDisplay = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: targetDisplay.id) else {
            keystrokeOverlay.hide()
            return
        }
        keystrokeOverlay.update(controller: model.keystrokeHUD, on: screen)
    }

    private func syncSnapZoneOverlay() {
        guard isStarted,
              !isFullscreenHidden,
              !powerLifecycle.isSuspended,
              model.windowDragSnap.isEnabled,
              model.windowDragSnap.isDraggingNearNotch,
              let targetDisplay = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: targetDisplay.id) else {
            snapZoneOverlay.hide()
            return
        }
        let metrics = resolvedMetrics(for: targetDisplay)
        let anchor = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        snapZoneOverlay.update(monitor: model.windowDragSnap, on: screen, capsuleRect: anchor)
    }

    private func syncVisualizerTimer() {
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

    private func syncUnderNotchWaveform() {
        let audioActive = model.globalAudioOutput.isAudioOutputActive
        let shouldShow = isStarted
            && !isFullscreenHidden
            && !powerLifecycle.isSuspended
            && !stateMachine.isExpanded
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

    private func resolveTargetDisplay(for preferredID: UInt32?) -> DisplayInfo? {
        let displays = DisplayResolver.connectedDisplays()
        if let preferredID, let exact = displays.first(where: { $0.id == preferredID }) {
            return exact
        }
        return DisplayResolver.resolve(
            displays: displays,
            selection: model.workspace.displaySelection,
            preferredID: model.workspace.preferredDisplayID
        ).first
    }

    private func resolvedMetrics(for display: DisplayInfo) -> ResolvedNotchMetrics {
        DeviceDisplayProfile.resolveMetrics(
            for: display,
            mode: model.workspace.deviceProfilePreset,
            override: model.workspace.override(for: display.id),
            defaultWingPadding: model.workspace.notchWingPadding,
            defaultMaxWidth: model.workspace.notchMaxWidth,
            defaultCapsuleHeight: model.workspace.capsuleHeight,
            defaultCornerRadius: model.workspace.capsuleCornerRadius,
            defaultFloatingTopInset: model.workspace.floatingTopInset
        )
    }

    private func capsuleSize(for display: DisplayInfo, metrics: ResolvedNotchMetrics? = nil) -> CGSize {
        let active = WorkspaceActionRegistry.activeModules(for: model).subtracting([.power])
        let visible = model.workspace.visibleCompactModules(active: active, maxCount: 4)
        let resolved = metrics ?? resolvedMetrics(for: display)
        return DisplayResolver.restingCapsuleSize(for: resolved, extraIndicatorCount: max(0, visible.count - 1))
    }

    private func anchorRect(for display: DisplayInfo, metrics: ResolvedNotchMetrics) -> CGRect {
        let size = capsuleSize(for: display, metrics: metrics)
        let width = min(size.width, max(80, display.frame.width - 24))
        let height: CGFloat
        let y: CGFloat
        if metrics.hasNotch {
            height = size.height
            y = display.frame.maxY - height
        } else {
            height = size.height
            y = display.frame.maxY - metrics.floatingTopInset - height
        }
        let x = display.frame.midX - width / 2
        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }

    private func rebuildCapsules() {
        guard isStarted else { return }
        dismissEventPopup()
        let displays = DisplayResolver.connectedDisplays()
        let targets = DisplayResolver.resolve(
            displays: displays,
            selection: model.workspace.displaySelection,
            preferredID: model.workspace.preferredDisplayID
        )
        let targetIDs = Set(targets.map(\.id))

        for (id, panel) in capsulePanels where !targetIDs.contains(id) {
            panel.orderOut(nil)
            capsulePanels.removeValue(forKey: id)
        }

        for display in targets {
            let metrics = resolvedMetrics(for: display)
            let panel = capsulePanels[display.id] ?? makeCapsulePanel(for: display, metrics: metrics)
            capsulePanels[display.id] = panel
            panel.hasShadow = !metrics.hasNotch
            let rect = anchorRect(for: display, metrics: metrics)
            panel.setFrame(rect, display: true)
            if !isFullscreenHidden && !powerLifecycle.isSuspended {
                panel.orderFrontRegardless()
            }
        }
        updateFullscreenVisibility()
        syncUnderNotchWaveform()
        syncBluetoothAlert()
        syncTeleprompterOverlay()
        syncCameraMirrorOverlay()
        syncKeystrokeHUDOverlay()
        syncSnapZoneOverlay()
    }

    private func repositionCapsules() {
        guard isStarted else { return }
        let displays = DisplayResolver.connectedDisplays()
        for (id, panel) in capsulePanels {
            guard let display = displays.first(where: { $0.id == id }) else { continue }
            let metrics = resolvedMetrics(for: display)
            let rect = anchorRect(for: display, metrics: metrics)
            if panel.frame != rect {
                panel.setFrame(rect, display: true)
            }
        }
        syncUnderNotchWaveform()
        syncBluetoothAlert()
        syncTeleprompterOverlay()
        syncCameraMirrorOverlay()
        syncKeystrokeHUDOverlay()
        syncSnapZoneOverlay()
    }

    private func syncBluetoothAlert() {
        // Legacy floating Bluetooth alert is superseded by the unified notch dropdown.
        // Do not hide `notificationDropdown` here because `model.objectWillChange` fires frequently.
        bluetoothAlert.hide()
    }

    private func updateFullscreenVisibility() {
        guard isStarted else { return }
        let shouldHide = model.workspace.hideInFullscreen && FullscreenDetector.isMenuBarHiddenForFullscreen()
        isFullscreenHidden = shouldHide
        if shouldHide { dismissEventPopup() }
        model.isFullscreenHidden = shouldHide
        for panel in capsulePanels.values {
            if shouldHide || powerLifecycle.isSuspended {
                panel.orderOut(nil)
            } else {
                panel.orderFrontRegardless()
            }
        }
        syncVisualizerTimer()
        syncTeleprompterOverlay()
        syncCameraMirrorOverlay()
        syncKeystrokeHUDOverlay()
        syncSnapZoneOverlay()
    }

    private func handleEventPopup(_ state: PillState) {
        let previous = previousActivity
        previousActivity = state

        // Track-change alerts are opt-in so songs don't spam notifications after every track.
        // Always update `lastNotifiedTrackTitle` when music plays so pause/resume or Bluetooth
        // banners temporarily clearing `state.title` never cause duplicate alerts for the same track.
        let isNewTrack: Bool
        if !state.title.isEmpty {
            if previous == nil {
                lastNotifiedTrackTitle = state.title
                isNewTrack = false
            } else if state.title != lastNotifiedTrackTitle {
                lastNotifiedTrackTitle = state.title
                isNewTrack = model.workspace.trackChangeAlertsEnabled
            } else {
                isNewTrack = false
            }
        } else {
            isNewTrack = false
        }

        // If a track-change notification is currently visible and artwork loaded asynchronously, swap it in.
        if !state.title.isEmpty,
           let art = state.art ?? model.media.state.artwork ?? model.media.state.sourceAppIcon {
            notificationDropdown.updateArtworkIfMatching(
                id: "track|\(state.title)",
                artwork: art,
                accent: state.accent
            )
        }

        let event: BriefStatus?
        let isTrackEvent: Bool
        if let notice = state.notice {
            event = notice
            isTrackEvent = false
        } else if let banner = state.batteryBanner {
            event = BriefStatus(symbol: banner.isConnected ? "bolt.fill" : "battery.50",
                                text: banner.isConnected ? "Charging" : "On Battery",
                                color: banner.isConnected ? .green : .orange)
            isTrackEvent = false
        } else if let headphones = state.headphone {
            let battery = headphones.battery.map { " · \($0)%" } ?? ""
            event = BriefStatus(symbol: headphones.symbol, text: headphones.name + battery, color: .cyan)
            isTrackEvent = false
        } else if let previous, state.transfer, state.transfer != previous.transfer || state.transferStatus != previous.transferStatus {
            let label: String
            switch state.transferStatus {
            case .active: label = "File transfer started"
            case .complete: label = "File transfer complete"
            case .failed: label = "File transfer failed"
            }
            event = BriefStatus(symbol: "tray.and.arrow.down", text: label, color: .cyan)
            isTrackEvent = false
        } else if isNewTrack {
            event = BriefStatus(symbol: "music.note", text: state.title, color: state.accent)
            isTrackEvent = true
        } else if let previous, state.timer != nil, previous.timer == nil {
            event = BriefStatus(symbol: "timer", text: state.timer ?? "", color: .orange)
            isTrackEvent = false
        } else {
            event = nil
            isTrackEvent = false
        }

        guard event != lastEvent else { return }
        lastEvent = event
        guard let event else { return }

        let alertPriority: AlertPriority = (state.notice?.symbol == "bolt.fill" && state.notice?.color == .red) ? .critical : .normal
        guard !model.quietHours.shouldSuppressAlert(priority: alertPriority) else { return }

        let alertCategory: AlertCategory? = {
            if isTrackEvent { return .trackChange }
            if state.headphone != nil { return .bluetooth }
            if state.batteryBanner != nil || state.notice?.symbol == "bolt.fill" { return .battery }
            if state.notice?.symbol == "arrow.down.circle.fill" { return .downloads }
            if state.notice?.symbol == "externaldrive.fill" { return .usbMounts }
            if state.notice?.symbol == "timer" || event.symbol == "timer" { return .focusTimer }
            if state.notice?.symbol == "camera.fill" && state.notice?.text == "Camera active" { return .cameraGuard }
            if state.notice?.text.hasPrefix("Ran \"") == true { return .shortcuts }
            return nil
        }()
        if let alertCategory, !model.haptics.isAlertEnabled(alertCategory) {
            return
        }

        let module: WorkspaceModuleID = state.notice?.symbol == "bolt.fill" ? .power : state.notice != nil ? .systemHUD
            : state.batteryBanner != nil ? .power
            : event.symbol == "tray.and.arrow.down" ? .fileTray
            : event.symbol == "timer" ? .clock : .music
        guard model.workspace.shouldShowTransientAlert(for: module,
            isFullscreenHidden: isFullscreenHidden, isDragActive: model.isDragActive,
            isCommandEntryActive: model.isCommandEntryActive) else { return }
        guard isStarted, !isFullscreenHidden, !powerLifecycle.isSuspended,
              !model.isDragActive, !model.isCommandEntryActive, !stateMachine.isExpanded,
              let display = resolveTargetDisplay(for: expandedDisplayID) else { return }

        pendingEventTask?.cancel()
        pendingEventTask = nil
        let anchor = capsulePanels[display.id]?.frame
            ?? anchorRect(for: display, metrics: resolvedMetrics(for: display))
        let metrics = resolvedMetrics(for: display)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard let screen = DisplayResolver.screen(for: display.id) else { return }

        let isLevelNotice = state.notice != nil && (event.symbol.hasPrefix("speaker.") || event.symbol == "sun.max.fill")
        let levelProgress: Double? = isLevelNotice ? {
            if event.text == "Muted" { return 0 }
            let numeric = Double(event.text.replacingOccurrences(of: "%", with: ""))
            return numeric.map { min(1.0, max(0.0, $0 / 100.0)) }
        }() : nil

        let batteryPercent: Int? = {
            if let banner = state.batteryBanner { return banner.percentage }
            if let headphones = state.headphone { return headphones.battery }
            return nil
        }()

        let badgeText: String? = {
            if isLevelNotice { return event.text }
            if batteryPercent != nil { return nil }
            if state.headphone != nil { return "BT" }
            return nil
        }()

        let titleText: String = {
            if isLevelNotice {
                return event.symbol == "sun.max.fill" ? "Brightness" : "Volume"
            }
            if let headphones = state.headphone { return headphones.name }
            return event.text.isEmpty ? "Notification" : event.text
        }()

        let subtitleText: String? = {
            if isTrackEvent {
                let artist = model.media.state.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let source = model.media.state.sourceAppName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !artist.isEmpty { return artist }
                return source.isEmpty ? "Now Playing" : source
            }
            if let headphones = state.headphone {
                var parts: [String] = ["Connected"]
                if let details = headphones.details {
                    if let left = details.left { parts.append("L \(left)%") }
                    if let right = details.right { parts.append("R \(right)%") }
                    if let enclosure = details.enclosure { parts.append("Case \(enclosure)%") }
                }
                return parts.joined(separator: " · ")
            }
            return nil
        }()

        let artwork: NSImage? = isTrackEvent
            ? (state.art ?? model.media.state.artwork ?? model.media.state.sourceAppIcon)
            : nil

        let payloadID = isTrackEvent
            ? "track|\(state.title)"
            : "\(event.symbol)|\(titleText)|\(subtitleText ?? "")|\(batteryPercent.map(String.init) ?? badgeText ?? "")"

        let payload = NotificationDropdownPayload(
            id: payloadID,
            iconName: event.symbol,
            iconColor: event.color,
            artwork: artwork,
            title: titleText,
            subtitle: subtitleText,
            badgeText: badgeText,
            badgeColor: event.color,
            batteryPercent: batteryPercent,
            progress: levelProgress
        )

        let openTab: ActivityTab? = event.symbol == "tray.and.arrow.down" ? .fileTray
            : event.symbol == "timer" ? .clock
            : (isTrackEvent || state.headphone != nil) ? .music : nil

        let waveVisible = model.workspace.isEnabled(.music)
            && model.workspace.underNotchWaveformEnabled
            && model.media.state.isPlaying
            && model.media.state.hasMedia
        let verticalGap: CGFloat = waveVisible ? 19 : 10
        let duration: TimeInterval = isTrackEvent ? 3.2 : (state.headphone != nil ? 3.0 : (isLevelNotice ? 1.8 : 2.6))

        let showDropdown: @MainActor () -> Void = { [weak self] in
            guard let self, self.isStarted, !self.isFullscreenHidden,
                  !self.powerLifecycle.isSuspended, !self.stateMachine.isExpanded else { return }
            self.notificationDropdown.show(
                payload: payload,
                on: screen,
                capsuleRect: anchor,
                verticalGap: verticalGap,
                autoHideAfter: duration,
                onTap: { [weak self] in
                    self?.notificationDropdown.hide()
                    self?.showPanel(tab: openTab, reason: .click)
                }
            )
        }

        if !notificationDropdown.isVisible,
           !isLevelNotice,
           model.workspace.liquidRevealEnabled && !reducedMotion,
           let theme = LiquidGlowTheme.forStyle(model.workspace.liquidGlowStyle) {
            liquidSplash.play(
                on: screen,
                capsuleRect: anchor,
                cornerRadius: metrics.cornerRadius,
                theme: theme,
                reducedMotion: false
            )
            pendingEventTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled, let self else { return }
                self.pendingEventTask = nil
                showDropdown()
            }
        } else {
            showDropdown()
        }
    }

    private func dismissEventPopup() {
        pendingEventTask?.cancel()
        pendingEventTask = nil
        notificationDropdown.hide()
    }

    private func makeCapsulePanel(for display: DisplayInfo, metrics: ResolvedNotchMetrics) -> NotchCapsulePanel {
        let panel = NotchCapsulePanel(
            contentRect: anchorRect(for: display, metrics: metrics),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = !metrics.hasNotch
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        panel.onContextMenu = { [weak self, weak panel] event in
            guard let self, let panel else { return }
            self.presentContextMenu(for: display.id, event: event, in: panel)
        }

        let view = NotchCapsuleView(
            model: model,
            workspace: model.workspace,
            levels: levels,
            idleAnimation: model.idleAnimation,
            display: display,
            onToggle: { [weak self] in
                guard let self else { return }
                self.expandedDisplayID = display.id
                self.togglePanel()
            },
            onDropURLs: { [weak self] urls in
                guard let self else { return }
                _ = self.model.tray.addFiles(urls: urls)
                self.expandedDisplayID = display.id
                self.showPanel(tab: .fileTray)
            },
            onDragEntered: { [weak self] in
                guard let self, !self.stateMachine.isExpanded else { return }
                self.expandedDisplayID = display.id
                self.showPanel(tab: .fileTray, reason: .drag)
            },
            onHoverChanged: { [weak self] hovering in
                self?.handleCapsuleHoverChanged(hovering, displayID: display.id)
            }
        )
        panel.contentView = NSHostingView(rootView: view)
        return panel
    }

    private func presentContextMenu(for displayID: UInt32, event: NSEvent, in panel: NotchCapsulePanel) {
        guard isStarted, !isContextMenuOpen else { return }
        isContextMenuOpen = true
        defer { isContextMenuOpen = false }

        // Dismiss the expanded island (and any pending reveal/hover-open task or popup)
        // so the AppKit NSMenu always renders unobstructed above everything under the notch.
        dismissEventPopup()
        hidePanel()

        let menu = makeContextMenu(for: displayID)
        let screenPoint = panel.convertPoint(toScreen: event.locationInWindow)
        let anchorX = min(max(screenPoint.x, panel.frame.minX + 8), panel.frame.maxX - 8)
        let anchor = NSPoint(x: anchorX, y: panel.frame.minY - 4)
        menu.popUp(positioning: nil, at: anchor, in: nil)
    }

    private func makeContextMenu(for displayID: UInt32) -> NSMenu {
        let menu = NSMenu(title: "Dynamic Pill")
        menu.autoenablesItems = true

        func addItem(_ title: String, action: @escaping @MainActor () -> Void) {
            let target = NotchMenuActionTarget(action)
            let item = NSMenuItem(title: title, action: #selector(NotchMenuActionTarget.invoke), keyEquivalent: "")
            item.target = target
            item.representedObject = target
            menu.addItem(item)
        }

        addItem("Open Dynamic Pill") { [weak self] in
            guard let self else { return }
            self.expandedDisplayID = displayID
            self.showPanel(tab: nil, reason: .click)
        }
        addItem("Settings & Welcome…") { [weak self] in
            guard let self else { return }
            self.hidePanel()
            SettingsWindow.shared.show(self.model)
        }
        menu.addItem(.separator())
        addItem(model.keepAwake.isActive ? "Turn Off Keep Awake" : "Keep Awake") { [weak self] in
            self?.model.keepAwake.toggle()
        }
        addItem(model.workspace.hideNotchEnabled ? "Show Notch Bar" : "Hide Notch Bar") { [weak self] in
            guard let self else { return }
            self.model.workspace.setHideNotchEnabled(!self.model.workspace.hideNotchEnabled)
        }
        addItem(model.workspace.underNotchWaveformEnabled ? "Hide Music Wave" : "Show Music Wave") { [weak self] in
            guard let self else { return }
            self.model.workspace.setUnderNotchWaveformEnabled(!self.model.workspace.underNotchWaveformEnabled)
        }
        addItem("Pick Color (#HEX)") { [weak self] in
            self?.model.pickColor()
        }
        addItem(model.meetingKit.isMicMuted ? "Unmute Mic" : "Mute Mic") { [weak self] in
            _ = self?.model.meetingKit.toggleMicMute()
        }
        menu.addItem(.separator())
        addItem("Quit Dynamic Pill") { [weak self] in
            guard let self else { return }
            if let quit = self.model.onRequestQuit {
                quit()
            } else {
                NSApp.terminate(nil)
            }
        }
        return menu
    }

    private func updateExpandedPanelFrame(panel: NotchExpandedPanel, on targetDisplay: DisplayInfo, animated: Bool = false) {
        let panelWidth = CGFloat(model.workspace.panelWidth)
        let preferredHeight = CGFloat(model.workspace.panelHeight)
        let maxHeight = max(260, targetDisplay.visibleFrame.height - 64)
        let rawTarget: CGFloat
        if let ideal = reportedIdealHeight, ideal > 40 {
            rawTarget = ideal
        } else {
            let lyricsOpen = model.selectedTab == .music
                && model.lyricsEnabled
                && model.lyrics.isPanelOpen
                && model.media.currentPlatformTheme == nil
            let platformExtra: CGFloat = (model.selectedTab == .music && model.media.currentPlatformTheme != nil) ? 44 : 0
            let lyricsExtra: CGFloat
            if lyricsOpen {
                if case .loaded(let track) = model.lyrics.phase, !track.isEmpty, !track.instrumental {
                    lyricsExtra = 200
                } else {
                    lyricsExtra = 110
                }
            } else {
                lyricsExtra = 0
            }
            let hosting = panel.contentView as? NSHostingView<AnyView>
            hosting?.layoutSubtreeIfNeeded()
            let fittedHeight = hosting?.fittingSize.height ?? 0
            rawTarget = max(fittedHeight, preferredHeight + lyricsExtra + platformExtra)
        }
        let targetHeight = min(max(rawTarget, 150), maxHeight)
        let panelSize = CGSize(width: panelWidth, height: targetHeight)
        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        let topY = capsuleRect.minY - 6
        let rawX = capsuleRect.midX - panelSize.width / 2
        let minX = targetDisplay.visibleFrame.minX + 8
        let maxX = max(minX, targetDisplay.visibleFrame.maxX - panelSize.width - 8)
        let x = min(max(rawX, minX), maxX).rounded()
        let y = max(targetDisplay.visibleFrame.minY + 8, topY - targetHeight).rounded()
        let targetFrame = CGRect(x: x, y: y, width: panelSize.width.rounded(), height: panelSize.height.rounded())

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion && panel.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
        if revealState.isAppsDockOpen {
            appsDock.update(apps: model.snippets.pinnedApps, islandFrame: targetFrame, on: targetDisplay)
        }
    }

    private func ensureExpandedPanel() -> NotchExpandedPanel {
        if let expandedPanel { return expandedPanel }
        let initialWidth = CGFloat(model.workspace.panelWidth)
        let initialHeight = CGFloat(model.workspace.panelHeight)
        let panel = NotchExpandedPanel(
            contentRect: NSRect(x: 0, y: 0, width: initialWidth, height: initialHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]

        let root = ResizableExpandedPanelView(
            model: model,
            levels: levels,
            revealState: revealState,
            pinTray: { [weak self] in self?.keepPanelPinned(true) },
            onCloseHost: { [weak self] in self?.hidePanel() },
            onToggleAppsDock: { [weak self] in self?.toggleAppsDock() },
            onIdealHeightChange: { [weak self] height in
                guard let self else { return }
                if let existing = self.reportedIdealHeight, abs(existing - height) <= 1.0 { return }
                self.reportedIdealHeight = height
                guard self.stateMachine.isExpanded,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
            },
            onResize: { [weak self] width, height in
                guard let self, let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.model.workspace.setPanelWidth(Double(width))
                self.model.workspace.setPanelHeight(Double(height))
                self.updateExpandedPanelFrame(panel: panel, on: display)
            }
        )
        panel.contentView = NSHostingView(rootView: AnyView(root))
        self.expandedPanel = panel
        return panel
    }

    private func keepPanelPinned(_ pinned: Bool) {
        guard let panel = expandedPanel else { return }
        if pinned {
            panel.level = .floating
            panel.collectionBehavior = [.moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        } else {
            panel.level = .popUpMenu
            panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]
        }
    }

    private func installPanelMonitors() {
        removePanelMonitors()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, let panel = self.expandedPanel, panel.isVisible else { return }
                let mouse = NSEvent.mouseLocation
                if panel.frame.contains(mouse) { return }
                if let dockFrame = self.appsDock.currentFrame, dockFrame.contains(mouse) { return }
                if self.capsulePanels.values.contains(where: { $0.frame.contains(mouse) }) { return }
                self.hidePanel()
            }
        }
        panelClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let panel = self.expandedPanel, panel.isVisible, !self.isPinnedByClick else { return event }
            if panel.frame.contains(NSEvent.mouseLocation) {
                self.isPinnedByClick = true
                self.stopHoverExitMonitor()
            }
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.expandedPanel?.isVisible == true else { return event }
            if event.keyCode == 53 { // Escape
                self.hidePanel()
                return nil
            }
            if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "v" {
                if self.model.selectedTab == .fileTray {
                    self.model.tray.pasteFromClipboard()
                    return nil
                }
            }
            return event
        }
    }

    private func removePanelMonitors() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let panelClickMonitor {
            NSEvent.removeMonitor(panelClickMonitor)
            self.panelClickMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

private struct ResizableExpandedPanelView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var revealState: ExpandedRevealState
    let levels: MusicLevels
    let pinTray: () -> Void
    let onCloseHost: () -> Void
    let onToggleAppsDock: () -> Void
    let onIdealHeightChange: (CGFloat) -> Void
    let onResize: (CGFloat, CGFloat) -> Void

    @State private var dragStartSize: CGSize?

    init(
        model: ActivityModel,
        levels: MusicLevels,
        revealState: ExpandedRevealState,
        pinTray: @escaping () -> Void,
        onCloseHost: @escaping () -> Void,
        onToggleAppsDock: @escaping () -> Void,
        onIdealHeightChange: @escaping (CGFloat) -> Void,
        onResize: @escaping (CGFloat, CGFloat) -> Void
    ) {
        self.model = model
        self.workspace = model.workspace
        self.revealState = revealState
        self.levels = levels
        self.pinTray = pinTray
        self.onCloseHost = onCloseHost
        self.onToggleAppsDock = onToggleAppsDock
        self.onIdealHeightChange = onIdealHeightChange
        self.onResize = onResize
    }

    var body: some View {
        let width = CGFloat(workspace.panelWidth)
        let minHeight = CGFloat(workspace.panelHeight)
        ActivityPanel(
            model: model,
            levels: levels,
            panelWidth: width,
            isAppsDockOpen: revealState.isAppsDockOpen,
            pinTray: pinTray,
            onCloseHost: onCloseHost,
            onToggleAppsDock: onToggleAppsDock,
            onIdealHeightChange: onIdealHeightChange
        )
            .frame(width: width)
            .frame(minHeight: minHeight, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .opacity(revealState.isRevealed ? 1 : 0)
        .scaleEffect(x: revealState.isRevealed ? 1 : 0.91, y: revealState.isRevealed ? 1 : 0.85, anchor: .top)
        .offset(y: revealState.isRevealed ? 0 : -8)
        .overlay(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(.clear)
                    .frame(width: 22, height: 22)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.32))
                            .padding(6)
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                let base = dragStartSize ?? CGSize(width: workspace.panelWidth, height: workspace.panelHeight)
                                if dragStartSize == nil { dragStartSize = base }
                                let nextWidth = base.width + value.translation.width
                                let nextHeight = base.height + value.translation.height
                                onResize(nextWidth, nextHeight)
                            }
                            .onEnded { _ in
                                dragStartSize = nil
                            }
                    )
                    .help("Drag to resize panel")
                    .accessibilityLabel("Resize panel")
            }
    }
}

private struct NotchCapsuleView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var levels: MusicLevels
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    let display: DisplayInfo
    let onToggle: () -> Void
    let onDropURLs: ([URL]) -> Void
    let onDragEntered: () -> Void
    let onHoverChanged: (Bool) -> Void

    @State private var isDropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let metrics = DeviceDisplayProfile.resolveMetrics(
            for: display,
            mode: workspace.deviceProfilePreset,
            override: workspace.override(for: display.id),
            defaultWingPadding: workspace.notchWingPadding,
            defaultMaxWidth: workspace.notchMaxWidth,
            defaultCapsuleHeight: workspace.capsuleHeight,
            defaultCornerRadius: workspace.capsuleCornerRadius,
            defaultFloatingTopInset: workspace.floatingTopInset
        )
        let active = WorkspaceActionRegistry.activeModules(for: model).subtracting([.power])
        let candidates = workspace.visibleCompactModules(active: active).filter { $0 != .power }
        let visible = Array(candidates.prefix(4))
        let overflowCount = max(0, candidates.count - visible.count)

        let noticeToShow: BriefStatus? = {
            guard let notice = model.compact.notice,
                  model.workspace.shouldShowTransientAlert(
                      for: .systemHUD,
                      isFullscreenHidden: model.isFullscreenHidden,
                      isDragActive: model.isDragActive,
                      isCommandEntryActive: model.isCommandEntryActive
                  ) else { return nil }
            return notice
        }()
        let hudStyle = model.workspace.altHUDStyle

        HStack(spacing: 8) {
            if let notice = noticeToShow, hudStyle == .circularGauge {
                let fraction = hudFraction(from: notice.text)
                ZStack {
                    Circle().stroke(.white.opacity(0.22), lineWidth: 2)
                    if let fraction {
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(notice.color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Image(systemName: notice.symbol)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(notice.color)
                }
                .frame(width: 20, height: 20)
                if !notice.text.isEmpty {
                    Text(notice.text)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            } else if visible.isEmpty {
                HStack(spacing: 6) {
                    if isDropTargeted {
                        Circle()
                            .fill(.white.opacity(0.95))
                            .frame(width: 5, height: 5)
                    } else {
                        IdleNotchAnimationView(
                            spec: idleAnimation.spec,
                            isActive: !model.isFullscreenHidden && !isDropTargeted,
                            size: 16
                        )
                    }
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(isDropTargeted ? 0.95 : 0.42))
                }
            } else {
                ForEach(visible, id: \.self) { id in
                    indicator(for: id, isActive: active.contains(id))
                }
                if overflowCount > 0 {
                    Text("+\(overflowCount)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            if model.meetingKit.isCameraActive {
                Circle()
                    .fill(Color.green)
                    .frame(width: 5.5, height: 5.5)
                    .accessibilityLabel("Camera active")
            }
            if model.meetingKit.isMicMuted {
                Image(systemName: "mic.slash.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.red)
                    .accessibilityLabel("Microphone muted")
            } else if model.meetingKit.isMicActive {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 5.5, height: 5.5)
                    .accessibilityLabel("Microphone active")
            }
            if model.volumes.latestAlert != nil {
                Image(systemName: "externaldrive.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.cyan)
                    .accessibilityLabel("External volume mounted")
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if let notice = noticeToShow, hudStyle == .edgeBar {
                let fraction = hudFraction(from: notice.text) ?? 1.0
                GeometryReader { geo in
                    Capsule(style: .continuous)
                        .fill(.white.opacity(0.18))
                        .overlay(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(notice.color)
                                .frame(width: max(4, geo.size.width * fraction))
                        }
                }
                .frame(height: 3)
                .padding(.horizontal, 14)
                .padding(.bottom, 3)
                .transition(.opacity)
            }
        }
        .background(
            Group {
                if metrics.hasNotch {
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: metrics.cornerRadius,
                        bottomTrailingRadius: metrics.cornerRadius,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                    .fill(.black)
                } else {
                    RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                        .fill(.black.opacity(0.92))
                        .overlay(
                            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                                .strokeBorder(.white.opacity(isDropTargeted ? 0.65 : 0.16), lineWidth: isDropTargeted ? 1.5 : 0.7)
                        )
                }
            }
        )
        .contentShape(Rectangle())
        .onHover { hovering in onHoverChanged(hovering) }
        .onTapGesture { onToggle() }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            model.isDragActive = true
            guard !providers.isEmpty else {
                model.isDragActive = false
                return false
            }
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
                MainActor.assumeIsolated {
                    model.isDragActive = false
                    if !urls.isEmpty {
                        onDropURLs(urls)
                    }
                }
            }
            return true
        }
        .onChange(of: isDropTargeted) { _, targeted in
            model.isDragActive = targeted
            if targeted { onDragEntered() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(visible.isEmpty ? "Dynamic Pill" : visible.map(\.title).joined(separator: ", "))
        .accessibilityHint("Click to open the Dynamic Pill workspace")
        .animation(NotchAnimationTokens.animation(NotchAnimationTokens.hudTransition, reducedMotion: reduceMotion), value: visible)
    }

    private func hudFraction(from text: String) -> CGFloat? {
        if text.lowercased() == "muted" { return 0 }
        let digits = text.filter { $0.isNumber }
        guard let value = Double(digits) else { return nil }
        return CGFloat(min(1, max(0, value / 100.0)))
    }

    @ViewBuilder
    private func indicator(for id: WorkspaceModuleID, isActive: Bool) -> some View {
        switch id {
        case .music:
            HStack(spacing: 4) {
                if isActive {
                    WaveformView(bars: levels.bars, compact: true, height: 12, width: 1.6)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
                if model.workspace.compactLayout == .singleMain, isActive, !model.media.state.title.isEmpty {
                    Text(model.media.state.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        case .clock:
            HStack(spacing: 3) {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? .orange : .white.opacity(0.65))
                if let text = model.clock.current?.text {
                    Text(text)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
        case .fileTray:
            HStack(spacing: 3) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? .cyan : .white.opacity(0.65))
                if !model.tray.items.isEmpty {
                    Text("\(model.tray.items.count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        case .power:
            HStack(spacing: 3) {
                Image(systemName: model.battery.onExternalPower ? "battery.100.bolt" : "battery.75")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(model.battery.percentage <= 20 ? .red : .green)
                if model.battery.hasBattery {
                    Text("\(model.battery.percentage)%")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        case .lyrics:
            Image(systemName: "quote.bubble.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isActive ? .mint : .white.opacity(0.65))
        case .systemHUD:
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}
