import AppKit
import Combine

@main
@MainActor
final class NotchIslandApp: NSObject, NSApplicationDelegate {
    private var model: ActivityModel?
    private var bar: ActivityBar?
    private var notchHost: NotchOverlayHost?
    private var toolCoordinator: ToolOverlayCoordinator?
    private var miniSettings = MiniSettingsOverlayController()
    private var palette: CommandPaletteController?
    private var hotKeyCenter = GlobalHotKeyCenter()
    private var knockMonitor: KnockMonitor?
    private var hideNotchOverlay: HideNotchOverlayController?
    private var detachedHost: DetachedTabHost?
    private var workspaceObservations = Set<AnyCancellable>()
    private var sharedLevels: MusicLevels?
    private var sharedPowerLifecycle: SystemPowerLifecycle?
    private var forceMenuBarForChecks = false
    private var allowTerminate = false

    static func main() {
        let application = NSApplication.shared
        let delegate = NotchIslandApp()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let checking = CommandLine.arguments.contains("--check-activities")
        forceMenuBarForChecks = checking || CommandLine.arguments.contains("--check-clock")
        let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = ActivityModel(defaults: checking ? nil : .standard,
                                  trayDirectory: checking ? fixture.appendingPathComponent("Tray") : nil)
        self.model = model
        let levels = MusicLevels(liveAudio: !checking)
        let powerLifecycle = SystemPowerLifecycle { [weak self] suspended in
            self?.toolCoordinator?.handlePowerSuspended(suspended)
            self?.notchHost?.handlePowerSuspended(suspended)
            self?.bar?.handlePowerSuspended(suspended)
            self?.hideNotchOverlay?.setSuspended(suspended)
        }
        sharedLevels = levels
        sharedPowerLifecycle = powerLifecycle

        let controller = ActivityBar(model: model, levels: levels, powerLifecycle: powerLifecycle)
        bar = controller
        let overlay = NotchOverlayHost(model: model, levels: levels, powerLifecycle: powerLifecycle)
        notchHost = overlay
        let coordinator = ToolOverlayCoordinator(model: model, powerLifecycle: powerLifecycle)
        coordinator.anchorProvider = { [weak self] in
            guard let self else { return nil }
            if self.bar?.isHostActive == true {
                return self.bar?.primaryAnchor()
            }
            return self.notchHost?.primaryAnchor()
        }
        coordinator.onBeforeSnapOverlay = { [weak self] in
            guard let self else { return }
            if self.bar?.isHostActive == true {
                self.bar?.hidePanel()
            } else {
                self.notchHost?.dismissForSnapOverlay()
            }
        }
        toolCoordinator = coordinator
        if !checking {
            coordinator.start()
        }
        model.onPreviewLiquidReveal = { [weak self] in
            self?.notchHost?.previewLiquidReveal()
        }
        model.onRequestQuit = { [weak self] in
            self?.requestExplicitQuit()
        }
        model.onOpenCommandPalette = { [weak self] in
            guard let self else { return }
            self.activeHost()?.hidePanel()
            self.palette?.show(on: self.activeHost()?.primaryAnchorScreen())
        }
        model.onDismissActiveHost = { [weak self] in
            guard let self else { return }
            self.miniSettings.hide()
            if self.bar?.isHostActive == true {
                self.bar?.hidePanel()
            } else {
                self.notchHost?.dismissForSnapOverlay()
            }
        }
        model.multiTap.onDispatchAction = { [weak self] action in
            self?.dispatchTapAction(action, model: model)
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willPowerOffNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.allowTerminate = true
            }
            .store(in: &workspaceObservations)

        let commandPalette = CommandPaletteController(model: model) { [weak self] in
            self?.makeHostCallbacks(model: model) ?? .init()
        }
        palette = commandPalette

        applyPresentationMode(model.workspace.presentationMode, model: model)
        if !checking {
            NSApp.setActivationPolicy(model.workspace.showInDock ? .regular : .accessory)
            model.workspace.$showInDock
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { showInDock in
                    NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
                }
                .store(in: &workspaceObservations)
            _ = hotKeyCenter.register(shortcut: model.workspace.commandPaletteShortcut) { [weak self] in
                self?.palette?.toggle(on: self?.activeHost()?.primaryAnchorScreen())
            }
            let knock = KnockMonitor(modifier: model.workspace.knockModifier) { [weak self] in
                guard let self else { return }
                if self.bar?.isHostActive == true {
                    self.bar?.togglePanel()
                } else {
                    self.notchHost?.handleKnock()
                }
            }
            knock.start()
            knockMonitor = knock

            let hideNotch = HideNotchOverlayController()
            hideNotch.setFullscreenHidden(model.isFullscreenHidden)
            hideNotch.setSuspended(powerLifecycle.isSuspended)
            hideNotch.setEnabled(model.workspace.hideNotchEnabled)
            hideNotchOverlay = hideNotch

            let detached = DetachedTabHost(model: model, levels: levels)
            detached.sync(detached: model.workspace.detachedTabs)
            detachedHost = detached

            model.workspace.$knockModifier
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] modifier in
                    self?.knockMonitor?.setModifier(modifier)
                }
                .store(in: &workspaceObservations)
            model.workspace.$hideNotchEnabled
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] enabled in
                    self?.hideNotchOverlay?.setEnabled(enabled)
                }
                .store(in: &workspaceObservations)
            model.$isFullscreenHidden
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] hidden in
                    self?.hideNotchOverlay?.setFullscreenHidden(hidden)
                }
                .store(in: &workspaceObservations)
            model.workspace.$detachedTabs
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] tabs in
                    self?.detachedHost?.sync(detached: tabs)
                }
                .store(in: &workspaceObservations)
            model.workspace.$moduleConfigs
                .dropFirst()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.detachedHost?.sync(detached: model.workspace.detachedTabs)
                }
                .store(in: &workspaceObservations)
        }
        model.workspace.$presentationMode
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.applyPresentationMode(mode, model: model)
            }
            .store(in: &workspaceObservations)
        model.workspace.$commandPaletteShortcut
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] shortcut in
                guard let self, !checking else { return }
                _ = self.hotKeyCenter.register(shortcut: shortcut) { [weak self] in
                    self?.palette?.toggle(on: self?.activeHost()?.primaryAnchorScreen())
                }
            }
            .store(in: &workspaceObservations)
        if CommandLine.arguments.contains("--check-artwork") {
            Task { @MainActor in
                for _ in 0..<3 {
                    try? await Task.sleep(for: .seconds(3))
                    let media = model.media
                    let report = "Player=\(media.state.sourceBundleID) artwork=\(media.state.artwork != nil) displayed=\(media.cover.face.art === media.state.artwork) audioAnalysis=\(UserDefaults.standard.bool(forKey: "allowPlaybackAnalysis"))\n"
                    FileHandle.standardError.write(Data(report.utf8))
                }
            }
        }
        if CommandLine.arguments.contains("--check-spotify") {
            Task { @MainActor in
                for _ in 0..<5 {
                    try? await Task.sleep(for: .seconds(3))
                    let media = model.media
                    let player = ([media.state] + media.otherPlayers).first { $0.sourceBundleID == PlaybackDeck.spotify }
                    let status = "Spotify authorized=\(PlayerCommand.authorized(PlaybackDeck.spotify)) cover=\(player?.artwork != nil) position=\(player?.elapsedTime ?? -1) lyricsClock=\(model.lyrics.interpolatedElapsed())\n"
                    FileHandle.standardError.write(Data(status.utf8))
                }
            }
        }
        if CommandLine.arguments.contains("--request-safari") {
            WelcomeWindow.shared.show(model)
            model.media.requestSafariAccess()
        } else if !checking && !CommandLine.arguments.contains("--check-clock") && !UserDefaults.standard.bool(forKey: "welcomeCompleted") {
            WelcomeWindow.shared.show(model)
        }
        if checking && CommandLine.arguments.contains("--check-pointer") {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1400))
                await controller.observePointer()
                NSApp.terminate(nil)
            }
        } else if CommandLine.arguments.contains("--check-clock") {
            Task { @MainActor in
                for _ in 0..<10 {
                    controller.checkClock()
                    try? await Task.sleep(for: .seconds(1))
                }
                NSApp.terminate(nil)
            }
        } else if checking {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                let first = model.media.state
                var rendered = controller.verifyLayout()
                // A live track change must not overwrite the simultaneous
                // activity fixture halfway through a width measurement.
                controller.beginFixtureChecks()
                if CommandLine.arguments.contains("--check-placement") {
                    rendered = await controller.checkPlacement() && rendered
                }
                if CommandLine.arguments.contains("--check-popover") {
                    rendered = await controller.checkPowerMotion() && rendered
                    rendered = await controller.checkPromotion() && rendered
                    rendered = await controller.checkFileDrop(in: fixture) && rendered
                    rendered = await controller.checkClicks() && rendered
                    controller.testActivities()
                    try? await Task.sleep(for: .milliseconds(850))
                    rendered = controller.verifyLayout() && rendered
                    rendered = await controller.checkHover() && rendered
                    rendered = controller.verifyLayout() && rendered
                }
                try? await Task.sleep(for: .seconds(2))
                let last = model.media.state
                print("Status item and shared popover", rendered, "media", last.hasMedia,
                      "playing", last.isPlaying, "position changed", first.elapsedTime != last.elapsedTime)
                try? FileManager.default.removeItem(at: fixture)
                NSApp.terminate(nil)
            }
        }
    }

    func requestExplicitQuit() {
        allowTerminate = true
        NSApp.terminate(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if allowTerminate || forceMenuBarForChecks { return .terminateNow }
        for window in NSApp.windows where window.title == "Dynamic Pill" || window.title == "Dynamic Pill Settings" {
            window.orderOut(nil)
        }
        NSApp.setActivationPolicy(.accessory)
        model?.workspace.setShowInDock(false)
        model?.showRunningInNotchNotice()
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let model {
            SettingsWindow.shared.show(model)
        } else {
            activeHost()?.showPanel(tab: nil)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyCenter.unregister()
        knockMonitor?.stop()
        miniSettings.hide()
        hideNotchOverlay?.setEnabled(false)
        detachedHost?.stopAll()
        toolCoordinator?.stop()
        model?.shutdown()
    }

    private func dispatchTapAction(_ action: TapAction, model: ActivityModel) {
        switch action {
        case .none:
            return
        case .toggleIsland:
            miniSettings.hide()
            activeHost()?.togglePanel()
        case .miniSettings:
            let anchor: ToolOverlayCoordinator.Anchor? = {
                if bar?.isHostActive == true { return bar?.primaryAnchor() }
                return notchHost?.primaryAnchor()
            }()
            if let anchor {
                miniSettings.toggle(model: model, on: anchor.screen, anchorRect: anchor.rect)
            } else if let screen = NSScreen.main ?? NSScreen.screens.first {
                let rect = CGRect(x: screen.frame.midX - 90, y: screen.frame.maxY - 32, width: 180, height: 32)
                miniSettings.toggle(model: model, on: screen, anchorRect: rect)
            }
        case .openSettings:
            miniSettings.hide()
            activeHost()?.hidePanel()
            SettingsWindow.shared.show(model)
        case .cameraMirror:
            miniSettings.hide()
            model.cameraMirror.toggle()
        case .teleprompter:
            miniSettings.hide()
            model.teleprompter.toggleVisibility()
        case .commandPalette:
            miniSettings.hide()
            activeHost()?.hidePanel()
            palette?.toggle(on: activeHost()?.primaryAnchorScreen())
        case .openFileTray:
            miniSettings.hide()
            activeHost()?.showPanel(tab: .fileTray)
        case .openTools:
            miniSettings.hide()
            activeHost()?.showPanel(tab: .tools)
        case .toggleMicMute:
            _ = model.meetingKit.toggleMicMute()
        case .toggleKeepAwake:
            model.keepAwake.toggle()
        case .pickColor:
            miniSettings.hide()
            model.pickColor()
        case .captureScreen:
            miniSettings.hide()
            activeHost()?.hidePanel()
            Task { @MainActor in
                _ = await model.screenCapture.capture(mode: .selection, tray: model.tray)
            }
        case .toggleHideNotch:
            model.workspace.setHideNotchEnabled(!model.workspace.hideNotchEnabled)
        case .cleaningLock:
            miniSettings.hide()
            activeHost()?.hidePanel()
            _ = model.cleaningLock.start()
        case .togglePlayPause:
            model.media.togglePlayPause()
        }
    }

    private func activeHost() -> ActivityHost? {
        if forceMenuBarForChecks { return bar }
        return bar?.isHostActive == true ? bar : notchHost
    }

    private func applyPresentationMode(_ mode: PresentationMode, model: ActivityModel) {
        if forceMenuBarForChecks || mode == .menuBar {
            notchHost?.stop()
            bar?.start()
        } else {
            bar?.stop()
            notchHost?.start()
        }
        toolCoordinator?.syncAll()
    }

    private func makeHostCallbacks(model: ActivityModel) -> WorkspaceActionRegistry.HostCallbacks {
        .init(
            openPanel: { [weak self] in
                self?.activeHost()?.showPanel(tab: nil)
            },
            openTab: { [weak self] tab in
                self?.activeHost()?.showPanel(tab: tab)
            },
            openSettings: { [weak self] in
                model.showBattery = false
                model.showSettings = false
                self?.activeHost()?.hidePanel()
                SettingsWindow.shared.show(model)
            },
            openBattery: { [weak self] in
                guard model.battery.hasBattery else { return }
                model.showSettings = false
                model.showBattery = true
                model.battery.refreshEnergyDetails()
                self?.activeHost()?.showPanel(tab: nil)
            }
        )
    }
}
