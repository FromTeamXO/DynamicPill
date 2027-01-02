import AppKit
import SwiftUI

@MainActor
extension NotchOverlayHost {
    func resolveTargetDisplay(for preferredID: UInt32?) -> DisplayInfo? {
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

    func resolvedMetrics(for display: DisplayInfo) -> ResolvedNotchMetrics {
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

    func anchorRect(for display: DisplayInfo, metrics: ResolvedNotchMetrics) -> CGRect {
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

    func rebuildCapsules() {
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
    }

    func repositionCapsules() {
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
    }

    func syncBluetoothAlert() {
        // Legacy floating Bluetooth alert was superseded by the unified notch dropdown.
    }

    func updateFullscreenVisibility() {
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
                if self.model.multiTap.onDispatchAction != nil {
                    self.model.multiTap.registerTap()
                } else {
                    self.togglePanel()
                }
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

    func updateExpandedPanelFrame(panel: NotchExpandedPanel, on targetDisplay: DisplayInfo, animated: Bool = false) {
        let isPeeking = stateMachine.isPeeking
        let panelWidth: CGFloat
        let targetHeight: CGFloat
        if isPeeking {
            let summary = currentGlanceSummary()
            let fallbackWidth = NotchLiveGlanceLayout.preferredWidth(
                for: summary.primary,
                panelWidth: CGFloat(model.workspace.panelWidth)
            )
            let fallbackHeight = NotchLiveGlanceLayout.preferredHeight(
                primary: summary.primary,
                hasMediaDuration: model.media.state.duration > 0,
                secondaryChipCount: summary.secondaryChips.count
            )
            panelWidth = peekIdealSize?.width ?? fallbackWidth
            targetHeight = min(max(peekIdealSize?.height ?? fallbackHeight, 36), 240)
        } else {
            panelWidth = CGFloat(model.workspace.panelWidth)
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
            targetHeight = min(max(rawTarget, 150), maxHeight)
        }
        let panelSize = CGSize(width: panelWidth, height: targetHeight)
        let metrics = resolvedMetrics(for: targetDisplay)
        let capsuleRect = capsulePanels[targetDisplay.id]?.frame
            ?? anchorRect(for: targetDisplay, metrics: metrics)
        let topY = capsuleRect.minY - 4
        let rawX = capsuleRect.midX - panelSize.width / 2
        let minX = targetDisplay.visibleFrame.minX + 8
        let maxX = max(minX, targetDisplay.visibleFrame.maxX - panelSize.width - 8)
        let x = min(max(rawX, minX), maxX).rounded()
        let y = max(targetDisplay.visibleFrame.minY + 8, topY - targetHeight).rounded()
        let targetFrame = CGRect(x: x, y: y, width: panelSize.width.rounded(), height: panelSize.height.rounded())

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion && panel.isVisible {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = isPeeking ? NotchAnimationTokens.peekOpenDuration : NotchAnimationTokens.liquidMorphDuration
                ctx.timingFunction = isPeeking ? NotchAnimationTokens.peekOpenTiming : NotchAnimationTokens.liquidMorphTiming
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
        if !isPeeking && revealState.isAppsDockOpen {
            appsDock.update(apps: model.snippets.pinnedApps, islandFrame: targetFrame, on: targetDisplay)
        }
    }

    private func currentGlanceSummary() -> LiveGlanceSummary {
        let otherItems: [(bundleID: String, label: String, isPlaying: Bool, symbol: String)] = model.media.otherPlayers.prefix(2).map { other in
            let appName = model.media.playerName(other.sourceBundleID)
            let theme = MediaPlatformTheme.detect(
                bundleID: other.sourceBundleID,
                appName: appName,
                title: other.title,
                artist: other.artist,
                album: other.album,
                host: model.media.activeHosts[other.sourceBundleID]
            )
            return (
                bundleID: other.sourceBundleID,
                label: theme?.displayName ?? appName,
                isPlaying: other.isPlaying,
                symbol: theme?.symbol ?? (other.isPlaying ? "play.circle.fill" : "pause.circle")
            )
        }
        return LiveGlanceSummary.build(
            hasMedia: model.media.state.hasMedia,
            isMediaPlaying: model.media.state.isPlaying,
            otherPlayers: otherItems,
            timerText: model.clock.current?.text,
            isMicActive: model.meetingKit.isMicActive,
            isMicMuted: model.meetingKit.isMicMuted,
            isCameraActive: model.meetingKit.isCameraActive,
            airDropActive: model.airDrop.status != nil,
            stagedFileCount: model.tray.items.count,
            volumeAlertName: model.volumes.latestAlert?.name,
            latestDownloadName: model.receipts.latestDownload?.lastPathComponent
        )
    }

    func ensureExpandedPanel() -> NotchExpandedPanel {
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
            onExpandFromPeek: { [weak self] tab in self?.promotePeekToExpanded(tab: tab) },
            onPeekIdealHeightChange: { [weak self] height in
                guard let self else { return }
                let summary = self.currentGlanceSummary()
                let width = NotchLiveGlanceLayout.preferredWidth(
                    for: summary.primary,
                    panelWidth: CGFloat(self.model.workspace.panelWidth)
                )
                if let existing = self.peekIdealSize, abs(existing.height - height) <= 3.0 && abs(existing.width - width) <= 1.0 { return }
                self.peekIdealSize = CGSize(width: width, height: height)
                guard self.stateMachine.isPeeking,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
            },
            onIdealHeightChange: { [weak self] height in
                guard let self else { return }
                if let existing = self.reportedIdealHeight, abs(existing - height) <= 1.0 { return }
                self.reportedIdealHeight = height
                guard self.stateMachine.isExpanded,
                      let panel = self.expandedPanel,
                      let display = self.resolveTargetDisplay(for: self.expandedDisplayID) else { return }
                self.updateExpandedPanelFrame(panel: panel, on: display, animated: true)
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

    func installPanelMonitors() {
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

    func removePanelMonitors() {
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
