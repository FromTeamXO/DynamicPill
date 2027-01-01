import AppKit
import QuartzCore
import SwiftUI
import Combine
import UniformTypeIdentifiers

@main
@MainActor
final class NotchIslandApp: NSObject, NSApplicationDelegate {
    private var model: ActivityModel?
    private var bar: ActivityBar?
    private var notchHost: NotchOverlayHost?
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
        hideNotchOverlay?.setEnabled(false)
        detachedHost?.stopAll()
        model?.shutdown()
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

// AppKit owns the menu bar location, hit region, and visibility of this single
// item. No screen-sized panel, notch coordinates, or notch overlays are needed.
private final class PillImage: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // The resting pill only changes five small shapes. Reuse its rendered
    // background instead of rasterizing artwork and gradients on every beat.
    private var meters: [CALayer] = []
    var meterOrigin: CGFloat?
    func updateMeters(_ values: [CGFloat]) {
        guard meterOrigin != nil || !meters.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let origin = meterOrigin, let image else {
            for meter in meters { meter.isHidden = true }
            return
        }
        let width: CGFloat = 1.6
        if meters.isEmpty {
            wantsLayer = true
            meters = (0..<6).map { _ in
                let meter = CALayer()
                meter.backgroundColor = NSColor.white.withAlphaComponent(0.58).cgColor
                meter.zPosition = 1 // Above the backing image, including after AppKit relayout.
                meter.cornerRadius = width / 2
                layer?.addSublayer(meter)
                return meter
            }
        }
        for (index, meter) in meters.enumerated() {
            let height = WaveformView.compactHeight(index, bars: values)
            let x = bounds.maxX - image.size.width + origin + CGFloat(index) * width * 1.8
            meter.isHidden = false
            meter.frame = CGRect(x: x, y: bounds.midY - height / 2, width: width, height: height)
        }
    }
}

@MainActor
final class ActivityBar: NSObject, ActivityHost {
    private let item = NSStatusBar.system.statusItem(withLength: 60)
    private let popup = FloatingActivityPanel()
    private let artwork = PillImage(frame: .zero)
    private let model: ActivityModel
    private var compact = PillState()
    private var fitted = PillState()
    private var icons = PillState()
    private var iconTitleLimit: CGFloat = 0
    private var compression: CGFloat = 0
    private var compressionVelocity: CGFloat = 0
    private var compressionTarget: CGFloat = 0
    private var restoreTask: Task<Void, Never>?
    private var lastBudget: CGFloat = 0
    private var lastHeight: CGFloat = 0
    private var observations = Set<AnyCancellable>()
    private var compactUpdates: AnyCancellable?
    private var pointerTimer: AnyCancellable?
    private var visualizer: AnyCancellable?
    private var visualizerRate = 0
    private var powerLifecycle: SystemPowerLifecycle?
    private let levels: MusicLevels
    private(set) var isHostActive = true
    private var outlinePhase: Double = 0
    private var changedFrames = 0
    private var dragHover = false
    private var dropReveal: CGFloat = 0
    private var dropVelocity: CGFloat = 0

    private func highlightDrop(_ over: Bool) {
        guard dragHover != over else { return }
        dragHover = over
        if let button = item.button, !reducedMotion {
            startDisplayLink(with: button)
        } else {
            dropVelocity = 0
            dropReveal = over ? 1 : 0
            draw()
        }
    }
    private var reducedMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    init(
        model: ActivityModel,
        levels: MusicLevels = MusicLevels(liveAudio: !CommandLine.arguments.contains("--check-activities")),
        powerLifecycle: SystemPowerLifecycle? = nil
    ) {
        self.model = model
        self.levels = levels
        self.powerLifecycle = powerLifecycle
        super.init()
        guard let button = item.button else { return }
        // AppKit restores the distance from the trailing edge when attaching
        // the autosave name. A registration default leaves Command-drag edits
        // in the persistent domain in charge on all subsequent launches.
        let name = "NotchIsland.PinnedActivities"
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position " + name: 175])
        item.autosaveName = name
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        // Stay inside the native status item, using the vertical inset around
        // the standard 22-point button when the menu bar is taller.
        let surface = button.window?.contentView ?? button
        artwork.imageScaling = .scaleNone
        artwork.imageAlignment = .alignRight
        artwork.autoresizingMask = [.height]
        artwork.frame = NSRect(x: 8, y: 0, width: max(0, surface.bounds.width - 16), height: surface.bounds.height)
        artwork.setAccessibilityElement(false)
        surface.addSubview(artwork)
        localScroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                self?.handlePillScroll(event) == true
            }
            return handled ? nil : event
        }
        // A hosted status button can be shorter than its visible capsule.
        let receiver = FileReceiver(frame: surface.bounds)
        receiver.autoresizingMask = [.width, .height]
        receiver.onHover = { [weak self] in self?.highlightDrop($0) }
        receiver.onFiles = { [weak self] urls in
            self?.model.selectTab(.fileTray)
            self?.pinTray()
            self?.model.tray.addFiles(urls: urls)
        }
        surface.addSubview(receiver)
        popup.requestFrames = { [weak self] in
            guard let self, let button = self.item.button else { return }
            self.startDisplayLink(with: button)
        }
        model.lyrics.requestDrawerFrames = { [weak self] in
            guard let self else { return }
            if reducedMotion || !popup.isShown {
                model.lyrics.advanceDrawer(seconds: 0, finish: true)
            } else {
                popup.requestFrames?()
            }
        }
        popup.onPaste = { [weak self] in self?.pasteToTray() }
        // The hosted status item may never receive NSTrackingArea events.
        // Sampling just the cursor position needs no input-monitoring access.
        startPointerTimer()
        if self.powerLifecycle == nil {
            self.powerLifecycle = SystemPowerLifecycle { [weak self] suspended in
                self?.handlePowerSuspended(suspended)
            }
        }
        popup.appearance = NSAppearance(named: .darkAqua)
        popup.onWillClose = { [weak self] in self?.handlePanelWillClose() }
        popup.onDidClose = { [weak self] in self?.handlePanelDidClose() }
        popup.shouldStayOpen = { [weak self] in
            guard let self else { return false }
            return self.model.lyrics.isPanelOpen && self.model.lyrics.isPinned
        }
        model.onLyricsPinChanged = { [weak self] pinned in
            self?.popup.setPinned(pinned)
        }
        fullPanel()
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                     NSWindow.didChangeScreenNotification, NSWindow.didChangeOcclusionStateNotification] {
            NotificationCenter.default.publisher(for: name, object: button.window)
                .throttle(for: .milliseconds(35), scheduler: DispatchQueue.main, latest: true)
                .sink { [weak self] _ in self?.refitIfNeeded() }
                .store(in: &observations)
        }
        model.media.cover.$running.sink { [weak self] running in
            guard running, let self, let button = self.item.button else { return }
            self.startDisplayLink(with: button)
        }.store(in: &observations)
        compactUpdates = model.$compact.sink { [weak self] state in self?.update(state) }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.syncWaveform(); self?.draw() }.store(in: &observations)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification))
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refitIfNeeded() }.store(in: &observations)
    }

    private func update(_ state: PillState) {
        let effectiveState: PillState
        currentBanner = state.batteryBanner
        if let incoming = state.batteryBanner {
            displayedBatteryBanner = incoming
            effectiveState = state
            animateBattery(true)
        } else if batteryReveal > 0 || batteryTarget > 0 {
            var transitional = state
            transitional.batteryBanner = displayedBatteryBanner
            transitional.powerConnected = displayedBatteryBanner?.isConnected ?? false
            effectiveState = reducedMotion ? state : transitional
            animateBattery(false)
        } else {
            displayedBatteryBanner = nil
            effectiveState = state
        }

        // A snapshot crossfade would paint the old art on top of its turning face.
        if model.media.cover.running {
            outgoing = nil
            transitionProgress = 1
        } else if skipReveal == nil, !reducedMotion, effectiveState.changesPresentation(from: compact),
           let image = artwork.image, let button = item.button {
            outgoing = image
            transitionStart = CACurrentMediaTime()
            transitionProgress = 0
            startDisplayLink(with: button)
        }
        compact = effectiveState
        var description: [String] = []
        if let device = effectiveState.headphone {
            description.append(device.label)
            if CommandLine.arguments.contains("--check-headphones") {
                let message = "Headphones connected, battery available: \(device.battery != nil)\n"
                FileHandle.standardError.write(Data(message.utf8))
            }
        }
        if effectiveState.showMusic { description.append(effectiveState.title) }
        if effectiveState.playerCount > 1 { description.append("\(effectiveState.playerCount) media players") }
        if let timer = effectiveState.timer { description.append("Timer \(timer)") }
        if let battery = effectiveState.batteryBanner {
            description.append(battery.isConnected ? "Power connected \(battery.percentage)%" : "Power disconnected \(battery.percentage)%")
        }
        if effectiveState.batteryBanner == nil, let percent = effectiveState.idleCharge {
            description.append("Battery \(percent)%" + (effectiveState.isCharging ? ", power connected" : ""))
        } else if effectiveState.isCharging, effectiveState.batteryBanner == nil, let percent = effectiveState.batteryPercent {
            description.append("Power connected \(percent)%")
        }
        if effectiveState.mic { description.append("Microphone in use") }
        if effectiveState.camera { description.append("Camera in use") }
        if effectiveState.transfer { description.append(effectiveState.transferStatus.label) }
        let label = description.isEmpty ? "Live Activities" : description.joined(separator: " · ")

        item.button?.setAccessibilityLabel(label)
        lastBudget = 0
        refitIfNeeded()
    }

    private var space: MenuBarSpace? {
        guard let window = item.button?.window, let screen = window.screen ?? NSScreen.main else { return nil }
        return MenuBarSpace(frame: window.frame, screen: screen.frame, rightArea: screen.auxiliaryTopRightArea)
    }

    private var widthBudget: CGFloat { space?.budget ?? 204 }

    private func wantsIcons(_ room: MenuBarSpace?) -> Bool {
        if compact.iconsOnly { return true }
        guard let room else { return false }
        // The idle gauge needs far less room than a song title. Transient
        // occlusion alone should not hide a percentage that fits.
        if compact.idleCharge != nil {
            return room.prefersCompactBattery(currentlyCompact: compressionTarget == 1)
        }
        // Some menu bar layouts move the window off the top row. Others
        // leave the old frame in place but mark the window as occluded.
        let occluded = item.button?.window?.occlusionState.contains(.visible) == false
        return room.prefersIcons(currentlyCompact: compressionTarget == 1)
            || (occluded && NSMenu.menuBarVisible())
    }

    private func setCompression(_ target: CGFloat, immediate: Bool = false) {
        compressionTarget = target
        guard !immediate, !reducedMotion, let button = item.button else {
            compression = target
            compressionVelocity = 0
            draw()
            return
        }
        if compression != target || compressionVelocity != 0 { startDisplayLink(with: button) }
    }

    private func refitIfNeeded() {
        guard let button = item.button else { return }
        let height = max(18, min(26, button.window?.contentView?.bounds.height ?? button.bounds.height))
        let room = space
        let available = room?.budget ?? 204
        let shouldFold = wantsIcons(room)
        let changed = available != lastBudget || height != lastHeight
        if changed {
            lastBudget = available
            lastHeight = height
            var regular = compact
            regular.iconsOnly = false
            let base = ActivityPill(state: regular, height: height)
            fitted = base.fitted(to: 204).state
            let small = base.iconLayout(available: available)
            icons = small.state
            iconTitleLimit = small.hoverTitleLimit ?? 0
            syncWaveform()
        }
        if shouldFold {
            restoreTask?.cancel()
            restoreTask = nil
            // An offscreen window may stop receiving display-link frames.
            let hidden = room?.displaced == true || button.window?.occlusionState.contains(.visible) == false
            if compressionTarget == 0 || (hidden && compression < 1) {
                setCompression(1, immediate: hidden || available < 130)
            }
        } else if compressionTarget == 1 && restoreTask == nil {
            restoreTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
                guard let self else { return }
                self.restoreTask = nil
                guard !self.wantsIcons(self.space) else { return }
                self.setCompression(0)
            }
        }
        if changed { draw() }
    }

    private func startPointerTimer() {
        guard pointerTimer == nil else { return }
        pointerTimer = Timer.publish(every: 0.05, tolerance: 0.008, on: .main, in: .common)
            .autoconnect().sink { [weak self] _ in self?.samplePointer() }
    }

    private func stopPointerTimer() {
        pointerTimer?.cancel()
        pointerTimer = nil
    }

    private func syncWaveform() {
        let musicActive = compact.showMusic && !reducedMotion
        let outlineActive = compact.outlineMode != .none && !reducedMotion

        if !musicActive { levels.reset() }
        if !outlineActive { outlinePhase = 0 }

        guard powerLifecycle?.isSuspended != true,
              musicActive || outlineActive || (compact.transfer && compact.transferStatus == .active && !reducedMotion) else {
            visualizer = nil
            return
        }
        let rate = ProcessInfo.processInfo.isLowPowerModeEnabled ? 20 : 30
        guard visualizer == nil || rate != visualizerRate else { return }
        visualizerRate = rate
        visualizer = Timer.publish(every: 1.0 / Double(rate), tolerance: 0.002, on: .main, in: .common)
            .autoconnect().sink { [weak self] _ in
                guard let self else { return }
                guard self.item.isVisible else { self.levels.reset(); return }
                var needsRedraw = self.compact.transfer && self.compact.transferStatus == .active && !self.reducedMotion
                let barsVisible = self.compression < 1 && self.fitted.showBars &&
                    self.item.button?.window?.occlusionState.contains(.visible) == true
                if self.compact.showMusic && !self.reducedMotion && (barsVisible || self.popup.isShown) {
                    let old = self.levels.bars
                    self.levels.tick(self.model.media.state, hovering: self.insideButton && !self.simulatedPointer && !self.dragHover, tempo: self.model.media.musicActive ? self.model.media.tempo : 0)
                    if old != self.levels.bars {
                        self.changedFrames &+= 1
                        if self.artwork.meterOrigin != nil {
                            self.artwork.updateMeters(self.levels.bars)
                        } else if self.compression < 1 && self.fitted.showBars {
                            needsRedraw = true
                        }
                    }
                }
                if self.compact.showMusic && !barsVisible && !self.popup.isShown {
                    self.levels.reset()
                }
                if self.reveal > 0 && self.compact.showMusic && !self.reducedMotion {
                    needsRedraw = true
                }
                if self.compact.outlineMode != .none && !self.reducedMotion {
                    self.outlinePhase = (CACurrentMediaTime() / 4.2).truncatingRemainder(dividingBy: 1.0)
                    needsRedraw = true
                }
                if needsRedraw && self.motion == nil { self.draw() }
            }
    }

    private func draw() {
        guard let button = item.button else { return }
        var pill = ActivityPill(state: fitted, bars: levels.bars, height: lastHeight,
                                dropReveal: dropReveal, opaque: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
                                reveal: reveal, batteryReveal: batteryReveal, outlinePhase: outlinePhase,
                                compactState: icons, compression: compression, hoverTitleLimit: iconTitleLimit,
                                outgoing: outgoing, transitionProgress: transitionProgress,
                                hoverPadding: !compact.showMusic && compact.idleCharge == nil && !compact.isCharging && compression == 0 && fitted.timer == nil ? 4 : 0,
                                animationTime: reducedMotion ? 0 : ProcessInfo.processInfo.systemUptime,
                                titleExpandTime: reducedMotion ? 0 : titleExpandStart,
                                powerHover: powerHover, coverFace: model.media.cover.face,
                                skipDirection: skipReveal?.direction, skipProgress: skipProgress)
        pill.separateBars = fitted.showBars && !reducedMotion && compression == 0 &&
            reveal == 0 && outgoing == nil && skipReveal == nil && dropReveal == 0 &&
            fitted.outlineMode == .none && !fitted.transfer && fitted.batteryBanner == nil
        let scale = max(2, button.window?.backingScaleFactor ?? 2)
        if var image = pill.image(scale: scale) {
            // A small optical adjustment keeps all five symbols and digits legible.
            if pill.separateBars && image.size.width > lastBudget {
                pill.separateBars = false
                guard let full = pill.image(scale: scale) else { return }
                image = full
            }
            if image.size.width > lastBudget {
                let ratio = lastBudget / image.size.width
                image.size = NSSize(width: lastBudget, height: floor(image.size.height * ratio))
            }
            let length = ceil(image.size.width)
            if item.length != length { item.length = length }
            if let surface = button.window?.contentView {
                let targetFrame = NSRect(x: 8, y: 0, width: max(image.size.width, surface.bounds.width - 16), height: surface.bounds.height)
                if artwork.frame != targetFrame { artwork.frame = targetFrame }
            }
            artwork.image = image
            artwork.meterOrigin = pill.separateBars ? pill.restingBarsX : nil
            artwork.updateMeters(levels.bars)
        }
    }

    private var hover = PillHover()
    private var motion: CADisplayLink?
    private var frameFallback: Timer?
    private var outgoing: NSImage?
    private var transitionStart = 0.0
    private var transitionProgress: CGFloat = 1
    private var renderedFrames = 0
    private var velocity: CGFloat = 0
    private var previousFrame: Double = 0
    private var reveal: CGFloat = 0
    private var titleTarget: CGFloat = 0
    private var titleExpandStart: TimeInterval = 0
    private var batteryReveal: CGFloat = 0
    private var batteryTarget: CGFloat = 0
    private var batteryVelocity: CGFloat = 0
    private var powerHover: CGFloat = 0
    private var powerVelocity: CGFloat = 0
    private var powerTarget: CGFloat = 0
    private var displayedBatteryBanner: BatteryBanner?
    private var currentBanner: BatteryBanner?
    private var autoOpened = false

    private func animateTitle(_ expanded: Bool) {
        let target: CGFloat = expanded ? 1 : 0
        guard target != titleTarget else { return }
        titleTarget = target
        if expanded { titleExpandStart = ProcessInfo.processInfo.systemUptime }
        guard !reducedMotion, let button = item.button else {
            finishTitleMotion()
            finishMotionIfSettled()
            return
        }
        startDisplayLink(with: button)
    }

    private func animateBattery(_ expanded: Bool) {
        let target: CGFloat = expanded ? 1 : 0
        guard target != batteryTarget else { return }
        batteryTarget = target
        guard !reducedMotion, let button = item.button else {
            finishBatteryMotion()
            finishMotionIfSettled()
            return
        }
        startDisplayLink(with: button)
    }

    private func startDisplayLink(with button: NSStatusBarButton) {
        guard motion == nil else { return }
        // AppKit can park a hosted status button's display link even when
        // its menu bar is visible. Drive the spring from the screen instead.
        guard let screen = button.window?.screen ?? NSScreen.main else {
            compression = compressionTarget
            compressionVelocity = 0
            finishMotionIfSettled(force: true)
            return
        }
        let link = screen.displayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        previousFrame = CACurrentMediaTime()
        motion = link
        link.add(to: .main, forMode: .common)
        // Older menu hosts and background Spaces can throttle callbacks.
        // Keep the timer alive only for the duration of a transition.
        let fallback = Timer(timeInterval: 1.0 / 60, target: self,
                             selector: #selector(fallbackFrame(_:)), userInfo: nil, repeats: true)
        fallback.tolerance = 0.001
        frameFallback = fallback
        RunLoop.main.add(fallback, forMode: .common)
    }

    // Use the main run loop directly. The last frame can retire its own
    // timer without cancelling a Combine subscription during delivery.
    @objc private func fallbackFrame(_ timer: Timer) {
        guard timer === frameFallback, let motion,
              CACurrentMediaTime() - previousFrame >= 0.024 else { return }
        frame(motion)
    }

    private func finishTitleMotion() {
        velocity = 0
        reveal = titleTarget
    }

    private func finishBatteryMotion() {
        batteryVelocity = 0
        batteryReveal = batteryTarget
        if displayedBatteryBanner != nil && batteryTarget == 0 && currentBanner == nil {
            displayedBatteryBanner = nil
            compact.batteryBanner = nil
            compact.powerConnected = false
            lastBudget = 0
            refitIfNeeded()
        }
    }

    private func finishMotionIfSettled(force: Bool = false) {
        let titleSettled = force || abs(reveal - titleTarget) < 0.0015 && abs(velocity) < 0.035
        let batterySettled = force || abs(batteryReveal - batteryTarget) < 0.0015 && abs(batteryVelocity) < 0.035
        let powerSettled = force || abs(powerHover - powerTarget) < 0.0015 && abs(powerVelocity) < 0.035
        if powerSettled { powerHover = powerTarget; powerVelocity = 0 }
        if titleSettled { finishTitleMotion() }
        if batterySettled { finishBatteryMotion() }
        if force {
            outgoing = nil
            transitionProgress = 1
        }
        let dropTarget: CGFloat = dragHover ? 1 : 0
        let dropSettled = force || abs(dropReveal - dropTarget) < 0.0015 && abs(dropVelocity) < 0.035
        if dropSettled { dropReveal = dropTarget; dropVelocity = 0 }
        if force && model.media.cover.running { model.media.cover.finish() }
        if force { popup.advance(at: CACurrentMediaTime(), finish: true) }
        if force { model.lyrics.advanceDrawer(seconds: 0, finish: true) }
        let pillSettled = skipReveal == nil && !model.media.cover.running && powerSettled && dropSettled && titleSettled && batterySettled && compression == compressionTarget && compressionVelocity == 0 && outgoing == nil
        if !model.lyrics.drawerMoving && !popup.reveal.running && pillSettled {
            frameFallback?.invalidate()
            frameFallback = nil
            motion?.invalidate()
            motion = nil
        }
        if !pillSettled || !model.lyrics.drawerMoving { draw() }
    }

    @objc private func frame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        guard now - previousFrame >= 0.005 else { return }
        let dt = min(0.08, now - previousFrame)
        previousFrame = now
        renderedFrames &+= 1
        if let cue = skipReveal {
            skipProgress = cue.progress(at: now, reduced: reducedMotion)
            if skipProgress == 0 { skipReveal = nil }
        }
        if model.lyrics.drawerMoving {
            model.lyrics.advanceDrawer(seconds: dt, finish: reducedMotion)
            popup.resizeKeepingTopEdge()
        }
        popup.advance(at: now, finish: reducedMotion)
        model.media.cover.advance(at: now)
        if outgoing != nil {
            let t = min(1, max(0, (now - transitionStart) / 0.34))
            transitionProgress = t * t * t * (10 + t * (6 * t - 15))
            if t >= 1 { outgoing = nil }
        }

        func stepSpring(value: inout CGFloat, velocity: inout CGFloat, target: CGFloat, openFreq: Double, closeFreq: Double) -> Bool {
            let frequency = target >= value ? openFreq : closeFreq
            let displacement = value - target
            let momentum = velocity + frequency * displacement
            let decay = exp(-frequency * dt)
            value = min(1, max(0, target + (displacement + momentum * dt) * decay))
            velocity = (velocity - frequency * momentum * dt) * decay
            return abs(value - target) < 0.0015 && abs(velocity) < 0.035
        }

        _ = stepSpring(value: &dropReveal, velocity: &dropVelocity, target: dragHover ? 1 : 0, openFreq: 24, closeFreq: 19)
        _ = stepSpring(value: &reveal, velocity: &velocity, target: titleTarget, openFreq: 13.5, closeFreq: 14.5)
        _ = stepSpring(value: &powerHover, velocity: &powerVelocity, target: powerTarget, openFreq: 15, closeFreq: 16)
        _ = stepSpring(value: &batteryReveal, velocity: &batteryVelocity, target: batteryTarget, openFreq: 13.5, closeFreq: 14.5)
        let sizeSettled = reducedMotion || stepSpring(value: &compression, velocity: &compressionVelocity, target: compressionTarget,
                                                        openFreq: 18, closeFreq: 13.5)
        if sizeSettled {
            compression = compressionTarget
            compressionVelocity = 0
        }
        finishMotionIfSettled(force: reducedMotion)
    }

    private var feedbackCount = 0
    // Keep the real mouse out of synthetic hover sequences between checks.
    // --check-pointer still exercises actual cursor tracking.
    private let simulatedPointer = CommandLine.arguments.contains("--check-activities")
        && !CommandLine.arguments.contains("--check-pointer")
    private var testInside: Bool?
    private var lastSpaceCheck = 0.0

    private var insideButton: Bool {
        if simulatedPointer { return testInside ?? false }
        guard let window = item.button?.window, item.isVisible,
              window.occlusionState.contains(.visible) else { return false }
        // The rendered capsule is taller than NSStatusBarButton. Include
        // the entire menu row and exclude the gaps between adjacent items.
        return window.frame.insetBy(dx: 6, dy: 0).contains(NSEvent.mouseLocation)
    }

    private func setPowerHover(_ over: Bool) {
        let target: CGFloat = over ? 1 : 0
        guard target != powerTarget else { return }
        powerTarget = target
        if !reducedMotion, let button = item.button {
            startDisplayLink(with: button)
        } else {
            powerHover = target
            powerVelocity = 0
            draw()
        }
    }

    // The status item grows to the left. Keep the bolt fixed at its
    // trailing edge and include the exposed digits while reading them.
    private func overPower(inside: Bool) -> Bool {
        let state = compression > 0.5 ? icons : fitted
        guard inside, state.isCharging, state.batteryPercent != nil,
              let window = item.button?.window else { return false }
        let distance = testBoltDistance ?? (window.frame.maxX - 8 - NSEvent.mouseLocation.x)
        return state.containsPower(at: distance, expanded: powerTarget == 1)
    }

    private var testBoltDistance: CGFloat?

    private var skipReveal: SkipReveal?
    private var skipProgress: CGFloat = 0

    private func skip(_ direction: TrackSwipe.Action) {
        guard model.media.state.hasMedia, model.media.canTransport else { return }
        outgoing = nil
        transitionProgress = 1
        skipReveal = SkipReveal(direction: direction, start: CACurrentMediaTime())
        if let button = item.button { startDisplayLink(with: button) }
        switch direction {
        case .next: model.media.nextTrack()
        case .previous: model.media.previousTrack()
        }
    }

    private var pillSwipe = PillSwipe()
    nonisolated(unsafe) private var localScroll: Any?
    nonisolated(unsafe) private var hostedScroll: Any?

    deinit {
        if let localScroll { NSEvent.removeMonitor(localScroll) }
        if let hostedScroll { NSEvent.removeMonitor(hostedScroll) }
    }

    // The menu bar host can receive the scroll instead of our button window.
    // Listen for its scroll events only while the cursor is inside this item.
    private func watchHostedScroll(_ inside: Bool) {
        if inside && hostedScroll == nil {
            let preferences = GesturePreferences()
            guard preferences.tracks || preferences.volume else { return }
            hostedScroll = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                MainActor.assumeIsolated {
                    _ = self?.handlePillScroll(event)
                }
            }
        } else if !inside {
            if let hostedScroll { NSEvent.removeMonitor(hostedScroll); self.hostedScroll = nil }
            pillSwipe = PillSwipe()
        }
    }

    private func handlePillScroll(_ event: NSEvent) -> Bool {
        guard insideButton, !simulatedPointer, !dragHover,
              NSEvent.pressedMouseButtons == 0, !model.media.isScrubbing,
              event.hasPreciseScrollingDeltas, !event.modifierFlags.contains(.control) else {
            pillSwipe = PillSwipe()
            return false
        }
        guard let action = pillSwipe.sample(time: event.timestamp, phase: event.phase,
            momentum: !event.momentumPhase.isEmpty, dx: event.scrollingDeltaX,
            dy: event.scrollingDeltaY, natural: event.isDirectionInvertedFromDevice) else { return false }
        guard let resolved = GesturePreferences().resolve(action) else { return false }
        switch resolved {
        case .volume(let delta): model.hud.adjustVolume(by: delta)
        case .next where model.media.state.hasMedia: skip(.next)
        case .previous where model.media.state.hasMedia: skip(.previous)
        default: return false
        }
        return true
    }

    private func samplePointer() {
        let now = CACurrentMediaTime()
        // Recover even if a launch, Space switch or overflow transition
        // changed the remote window without delivering a move notification.
        if now - lastSpaceCheck >= 0.35 {
            lastSpaceCheck = now
            refitIfNeeded()
        }
        let inside = insideButton
        watchHostedScroll(inside && !simulatedPointer)
        let onBolt = !dragHover && overPower(inside: inside)
        if onBolt && powerTarget == 0 {
            if testInside == nil && NSEvent.pressedMouseButtons == 0 {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
            if autoOpened { popup.performClose(nil) }
            if !popup.isShown { animateTitle(false) }
            hover = PillHover()
        }
        setPowerHover(onBolt)
        guard !onBolt, !popup.isShown || autoOpened else { return }
        let overPanel = autoOpened && testInside == nil && popup.containsPointer
        let held = (testInside == nil && NSEvent.pressedMouseButtons != 0) || dragHover || model.airDrop.isPresenting
        let limit = compressionTarget == 1 ? iconTitleLimit : fitted.nameLimit
        let inline = compact.showMusic && limit > 0
        switch hover.sample(at: now, inside: inside, inPanel: overPanel, held: held, inlineTitle: inline) {
        case .none: break
        case .expand:
            let fresh = reveal < 0.2
            animateTitle(true)
            if fresh {
                feedbackCount += 1
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        case .present:
            autoOpened = true
            show()
        case .retract:
            animateTitle(false)
        case .dismiss:
            popup.performClose(nil)
        }
    }

    @objc private func pasteToTray() {
        pinTray()
        model.tray.pasteFromClipboard()
    }

    private func pinTray() {
        hover.suppressUntilExit()
        autoOpened = false
        if !popup.isShown {
            show()
        } else if popup.contentViewController is PanelHost<MusicPreview> {
            fullPanel()
        }
        popup.bringForward()
    }

    @objc private func toggle() {
        if testInside == nil, NSApp.currentEvent?.type == .rightMouseUp, let button = item.button {
            let menu = NSMenu()
            let settings = menu.addItem(withTitle: "Settings & Welcome…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
            settings.target = self
            settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
            menu.addItem(.separator())
            let paste = menu.addItem(withTitle: "Paste into File Tray", action: #selector(pasteToTray), keyEquivalent: "v")
            paste.target = self
            paste.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
            menu.addItem(.separator())
            let quit = menu.addItem(withTitle: "Quit Dynamic Pill", action: #selector(quitApp), keyEquivalent: "q")
            quit.target = self
            quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: button)
        } else if let cue = skipReveal, skipProgress > 0.85,
                  let window = artwork.window, let image = artwork.image,
                  NSApp.currentEvent?.type == .leftMouseUp,
                  GesturePreferences().tracks,
                  cue.direction == .next
                    ? window.frame.maxX - 8 - NSEvent.mouseLocation.x < lastHeight
                    : NSEvent.mouseLocation.x - (window.frame.maxX - 8 - image.size.width) < lastHeight {
            skip(cue.direction)
        } else if popup.isShown && !autoOpened {
            hover.suppressUntilExit()
            popup.performClose(nil)
        } else {
            pinTray()
        }
    }

    @objc private func openSettingsFromMenu() {
        if popup.isShown { popup.performClose(nil) }
        SettingsWindow.shared.show(model)
    }

    @objc private func quitApp() {
        if let delegate = NSApp.delegate as? NotchIslandApp {
            delegate.requestExplicitQuit()
        } else {
            NSApp.terminate(nil)
        }
    }

    private func fullPanel() {
        let content = ActivityPanel(
            model: model,
            levels: levels,
            pinTray: { [weak self] in self?.pinTray() },
            onCloseHost: { [weak self] in self?.popup.performClose(nil) }
        )
        let host = NSHostingController(rootView: PanelSurface(reveal: popup.reveal, content: content))
        host.sizingOptions = [.preferredContentSize]
        popup.contentViewController = host
    }

    func handlePowerSuspended(_ suspended: Bool) {
        if suspended {
            stopPointerTimer()
            levels.reset()
            visualizer = nil
            if popup.isShown { popup.performClose(nil) }
        } else if isHostActive {
            refitIfNeeded()
            syncWaveform()
            startPointerTimer()
        }
    }

    func start() {
        isHostActive = true
        item.isVisible = true
        refitIfNeeded()
        syncWaveform()
        startPointerTimer()
        draw()
    }

    func stop() {
        isHostActive = false
        hidePanel()
        stopPointerTimer()
        levels.reset()
        visualizer = nil
        item.isVisible = false
    }

    func showPanel(tab: ActivityTab?) {
        guard isHostActive else { return }
        if let tab { model.selectTab(tab) }
        fullPanel()
        show()
    }

    func hidePanel() {
        if popup.isShown { popup.performClose(nil) }
    }

    func togglePanel() {
        if popup.isShown {
            hidePanel()
        } else {
            showPanel(tab: nil)
        }
    }

    func primaryAnchorScreen() -> NSScreen? {
        item.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    func show() {
        guard let button = item.button, !popup.isShown else { return }
        if !autoOpened { model.buds.refreshIfNeeded() }
        model.media.updateLiveElapsed()
        if !autoOpened { animateTitle(true) }
        if autoOpened && compact.showMusic && compact.timer == nil && !compact.transfer {
            let content = MusicPreview(media: model.media, levels: levels)
            let host = NSHostingController(rootView: PanelSurface(reveal: popup.reveal, content: content))
            host.sizingOptions = [.preferredContentSize]
            popup.contentViewController = host
        } else if popup.contentViewController is PanelHost<MusicPreview> {
            fullPanel()
        }
        popup.animates = !reducedMotion
        popup.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        model.media.panelVisible = popup.isShown
        draw()
    }

    func handlePanelWillClose() {
        if insideButton { hover.suppressUntilExit() } else { hover = PillHover() }
        autoOpened = false
        animateTitle(false)
    }

    func handlePanelDidClose() {
        model.media.panelVisible = false
        model.collapseSubpanels()
        popup.setPinned(false)
        if popup.contentViewController is PanelHost<MusicPreview> { fullPanel() }
    }

    // Log outcomes only. No injection of tracking events or hover state.
    func observePointer() async {
        guard let window = item.button?.window else { return }
        if !CommandLine.arguments.contains("--use-current") {
            beginFixtureChecks()
            update(PillState(title: "Autumn Leaves"))
        }
        try? await Task.sleep(for: .milliseconds(1100))
        renderedFrames = 0
        print("TARGET", window.frame.midX, window.frame.midY, window.frame.height)
        fflush(nil)
        FileHandle.standardOutput.synchronizeFile()
        let checkPin = CommandLine.arguments.contains("--check-pin")
        for tick in 0..<60 {
            if checkPin && tick == 12 && insideButton && autoOpened {
                item.button?.performClick(nil)
            }
            if checkPin && tick == 34 {
                print("Pinned after exit", !insideButton && !autoOpened && popup.isShown &&
                      popup.contentViewController is PanelHost<ActivityPanel>)
                if popup.isShown { item.button?.performClick(nil) }
            }
            print("pointer", insideButton, "width", item.length, "reveal", Int(reveal*100),
                  "panel", popup.isShown, "haptics", feedbackCount, "frames", renderedFrames)
            FileHandle.standardOutput.synchronizeFile()
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func checkClock() {
        print(Date(), "Clock", model.clock.current?.text ?? "-", "pill", fitted.iconsOnly ? "icons" : (fitted.timer ?? "-"), "paused", fitted.paused, "levels", changedFrames, "active", model.media.musicActive, "playback")
        FileHandle.standardOutput.synchronizeFile()
    }

    func beginFixtureChecks() { compactUpdates?.cancel() }

    func testActivities() {
        update(PillState(title: "A long track title", timer: "24:00", mic: true, camera: true, transfer: true))
    }

    // Diagnostic only. Use real status items on the trailing side, so
    // the pill must yield space, then check recovery after removing them.
    func checkPlacement() async -> Bool {
        guard let window = item.button?.window else { return false }
        var extras = [NSStatusItem]()
        defer {
            extras.forEach { NSStatusBar.system.removeStatusItem($0) }
            update(model.compact)
        }
        update(PillState(title: "A long track title", timer: "24:00"))
        try? await Task.sleep(for: .milliseconds(1100))
        for _ in 0..<40 where compression != 0 || compressionTarget != 0 {
            try? await Task.sleep(for: .milliseconds(75))
        }
        let start = item.length
        print("Initial", window.frame, "room", space?.available ?? 0, "width", start, "visible", window.occlusionState.contains(.visible))
        for n in 0..<12 {
            guard let left = space?.available, left >= 208 else { break }
            let name = "NotchIsland.Test.\(n)"
            UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position " + name: 5 + n])
            let extra = NSStatusBar.system.statusItem(withLength: min(80, max(8, left - 192 - 16)))
            extra.autosaveName = name
            extra.button?.title = "·"
            extras.append(extra)
            try? await Task.sleep(for: .milliseconds(260))
        }
        try? await Task.sleep(for: .milliseconds(700))
        let small = item.length
        let folded = compression == 1 && icons.iconsOnly && !icons.showBars && small < start
            && window.occlusionState.contains(.visible) && space?.displaced == false && verifyLayout()
        print("Pressure", window.frame, "room", space?.available ?? 0, "icons", folded, "width", small)
        let hovered = await checkHover()
        extras.forEach { NSStatusBar.system.removeStatusItem($0) }
        extras.removeAll()
        try? await Task.sleep(for: .milliseconds(1550))
        for _ in 0..<40 where compression != 0 || compressionTarget != 0 {
            try? await Task.sleep(for: .milliseconds(75))
        }
        let recovered = compression == 0 && item.length == start && verifyLayout()
        print("Restored", recovered, "width", item.length, "compression", compression)
        return folded && hovered && recovered
    }

    // Exercise the real status window without toggling the Mac's power source.
    func checkPowerMotion() async -> Bool {
        testInside = false
        defer {
            testInside = nil
            testBoltDistance = nil
        }
        var state = PillState(title: "Power check", isCharging: true, batteryPercent: 78)
        update(state)
        try? await Task.sleep(for: .milliseconds(800))
        let idleWidth = item.length
        testBoltDistance = 14
        testInside = true
        try? await Task.sleep(for: .milliseconds(980))
        let peakWidth = item.length
        let expanded = powerHover == 1 && peakWidth > idleWidth && reveal == 0 && !popup.isShown
        testBoltDistance = 32
        try? await Task.sleep(for: .milliseconds(150))
        let stayed = powerHover == 1
        testInside = false
        try? await Task.sleep(for: .milliseconds(850))
        let retracted = powerHover == 0 && item.length == idleWidth
        print("Bolt hover", expanded, stayed, retracted, "widths", idleWidth, peakWidth, item.length)
        var banners = true
        for connected in [false, true] {
            state.isCharging = connected
            state.powerConnected = connected
            state.batteryBanner = BatteryBanner(kind: connected ? .connected : .disconnected, percentage: 78)
            update(state)
            try? await Task.sleep(for: .milliseconds(880))
            let shown = batteryReveal == 1 && compact.batteryBanner?.isConnected == connected
            let filledWidth = item.length
            state.batteryBanner = nil
            state.powerConnected = false
            update(state)
            try? await Task.sleep(for: .milliseconds(880))
            let closed = batteryReveal == 0 && compact.batteryBanner == nil && item.length < filledWidth
            print("Power", connected ? "connected" : "disconnected", shown, closed, filledWidth, item.length)
            banners = banners && shown && closed
        }
        var idle = true
        for charging in [false, true] {
            update(PillState(isCharging: charging, batteryPercent: 78))
            try? await Task.sleep(for: .milliseconds(650))
            let width = item.length
            testInside = true
            try? await Task.sleep(for: .milliseconds(900))
            let opened = popup.isShown && powerHover == 0 && (charging ? (width == item.length && width >= 70) : width < 55)
            testInside = false
            try? await Task.sleep(for: .milliseconds(1050))
            let closed = !popup.isShown && width == item.length
            print("Idle battery", charging ? "charging" : "unplugged", width, "hover", opened, "closed", closed)
            idle = idle && opened && closed && fitted.idleCharge == (charging ? 78 : nil)
        }
        return expanded && stayed && retracted && banners && idle
    }

    func checkPromotion() async -> Bool {
        guard let button = item.button else { return false }
        testInside = false
        defer { testInside = nil }
        var passed = true
        for musicOnly in [true, false] {
            update(PillState(title: "Autumn Leaves", timer: musicOnly ? nil : "24:00"))
            try? await Task.sleep(for: .milliseconds(450))
            testInside = true
            try? await Task.sleep(for: .milliseconds(1200))
            let preview = popup.contentViewController is PanelHost<MusicPreview>
            let hovered = popup.isShown && autoOpened && preview == musicOnly
            button.performClick(nil)
            testInside = false
            try? await Task.sleep(for: .milliseconds(650))
            let host = popup.contentViewController as? PanelHost<ActivityPanel>
            let frame = host?.view.window?.frame ?? .zero
            let pinned = popup.isShown && !autoOpened && frame.width == 358 && frame.height > 260
            if musicOnly && model.clock.current == nil && pinned {
                // Drive only the local presentation state. Do not issue a Clock command.
                model.clock.applyOptimistic(.start(25), minutes: 25)
                for delay in [100, 200, 350] {
                    try? await Task.sleep(for: .milliseconds(delay))
                    let active = host?.view.window?.frame ?? .zero
                    print("Timer transition", active)
                    passed = passed && abs(active.maxY - frame.maxY) <= 1 && abs(active.midX - frame.midX) <= 1
                }
                model.clock.clearOptimistic()
                try? await Task.sleep(for: .milliseconds(450))
            }
            button.performClick(nil)
            try? await Task.sleep(for: .milliseconds(750))
            let closed = !popup.isShown && reveal == 0
            print("Hover click", musicOnly ? "music" : "combined", hovered, "pinned", pinned, frame, "closed", closed)
            passed = passed && hovered && pinned && closed
        }
        return passed
    }

    func checkFileDrop(in directory: URL) async -> Bool {
        guard let surface = item.button?.window?.contentView,
              let receiver = surface.subviews.compactMap({ $0 as? FileReceiver }).first else { return false }
        let board = NSPasteboard.withUniqueName()
        let url = directory.appendingPathComponent("Test file.txt")
        defer { board.releaseGlobally(); testInside = nil }
        guard (try? Data("Sample".utf8).write(to: url)) != nil,
              board.writeObjects([url as NSURL]) else { return false }
        update(PillState(title: "Autumn Leaves"))
        testInside = true
        try? await Task.sleep(for: .milliseconds(1200))
        let preview = popup.contentViewController is PanelHost<MusicPreview>
        receiver.onHover?(true)
        try? await Task.sleep(for: .milliseconds(250))
        let highlighted = dropReveal > 0.8 && receiver.bounds.height == surface.bounds.height
        let accepted = receiver.receive(board)
        receiver.onHover?(false)
        testInside = false
        try? await Task.sleep(for: .milliseconds(850))
        let pinned = popup.isShown && !autoOpened && popup.contentViewController is PanelHost<ActivityPanel>
        let ready = model.tray.items.first?.fileName == url.lastPathComponent && !model.airDrop.isPresenting
        print("Tray drop", preview, highlighted, accepted, pinned, ready, dropReveal)
        popup.performClose(nil)
        try? await Task.sleep(for: .milliseconds(800))
        return preview && highlighted && accepted && pinned && ready && dropReveal == 0
    }

    func checkClicks() async -> Bool {
        testInside = false
        update(PillState(title: "A little more room"))
        try? await Task.sleep(for: .milliseconds(400))
        defer { testInside = nil }
        let compactWidth = artwork.image?.size.width ?? 0
        toggle()
        try? await Task.sleep(for: .milliseconds(135))
        let progress = reveal
        let panelProgress = popup.reveal.progress
        let openingWidth = artwork.image?.size.width ?? 0
        toggle()
        let continuous = abs(reveal - progress) < 0.01 && popup.reveal.progress == panelProgress
        try? await Task.sleep(for: .milliseconds(650))
        let closed = !popup.isShown && popup.reveal.progress == 0 && reveal == 0 && artwork.image?.size.width == compactWidth
        print("Click reversal", compactWidth, openingWidth, "progress", progress, "panel", panelProgress, "continuous", continuous, "closed", closed)
        return continuous && closed && panelProgress > 0 && panelProgress < 1 && progress > 0 && progress < 1 && openingWidth > compactWidth
    }

    func checkHover() async -> Bool {
        let before = feedbackCount
        let width = item.length
        testInside = true
        try? await Task.sleep(for: .milliseconds(640))
        let inline = item.length > width && !popup.isShown
        print("Inline hover", inline, "width", item.length, "haptics", feedbackCount - before)
        try? await Task.sleep(for: .milliseconds(460))
        let opened = popup.isShown && reveal == 1
        testInside = false
        for _ in 0..<40 {
            if !popup.isShown && reveal == 0 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(280))
        testInside = nil
        let closed = !popup.isShown && reveal == 0
        print("Hover opened", opened, "collapsed", closed, "audio changes", changedFrames)
        return opened && closed && inline && feedbackCount == before + 1
    }

    func verifyLayout() -> Bool {
        guard let button = item.button, let image = artwork.image else { return false }
        let fit = popup.contentViewController?.view.fittingSize ?? .zero
        print("Button", button.bounds.size, "image", image.size, "canvas", artwork.bounds.size, "panel", fit,
              "menu location", button.window?.frame ?? .zero)
        var fits = true
        if let window = button.window, let right = window.screen?.auxiliaryTopRightArea, window.frame.midX > window.screen!.frame.midX {
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            let gap = frame.midX - image.size.width / 2 - right.minX
            fits = gap >= 0
            print("Cutout clearance", gap, "timer digits", fitted.timer != nil && !fitted.iconsOnly && compression == 0)
        }
        return fits && image.size.width <= widthBudget && image.size.width <= button.bounds.width && image.size.height <= artwork.bounds.height &&
            fit.width >= 350 && fit.height >= 300
    }
}

private final class FileReceiver: NSView {
    var onFiles: (([URL]) -> Void)?
    var onHover: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Keep ordinary clicks and Command-dragging with NSStatusBarButton.
        if NSEvent.pressedMouseButtons == 0 || NSApp.currentEvent?.type == .leftMouseDown || NSApp.currentEvent?.type == .rightMouseDown || NSEvent.modifierFlags.contains(.command) {
            return nil
        }
        return super.hitTest(point)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) else { return [] }
        onHover?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onHover?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { onHover?(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { onHover?(false) }
        return receive(sender.draggingPasteboard)
    }

    func receive(_ board: NSPasteboard) -> Bool {
        let files = DropTrayManager.files(in: board)
        guard !files.isEmpty else { return false }
        onFiles?(files)
        return true
    }
}

private final class ActivityPopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
private final class FloatingActivityPanel {
    private let panel: ActivityPopoverPanel
    private weak var anchorView: NSView?
    private var anchorCenter: CGFloat = 0
    private var topEdge: CGFloat = 0
    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?
    nonisolated(unsafe) private var frameObserver: NSObjectProtocol?
    let reveal = PanelReveal()
    var requestFrames: (() -> Void)?

    var containsPointer: Bool {
        panel.isVisible && panel.frame.insetBy(dx: -5, dy: -10).contains(NSEvent.mouseLocation)
    }

    var animates = true
    private(set) var isShown = false
    var onPaste: (() -> Void)?
    var onWillClose: (() -> Void)?
    var onDidClose: (() -> Void)?
    var shouldStayOpen: (() -> Bool)?

    func setPinned(_ pinned: Bool) {
        panel.level = pinned ? .floating : .popUpMenu
        panel.collectionBehavior = pinned
            ? [.moveToActiveSpace, .ignoresCycle]
            : [.transient, .moveToActiveSpace, .ignoresCycle]
    }

    var appearance: NSAppearance? {
        get { panel.appearance }
        set { panel.appearance = newValue }
    }

    var contentViewController: NSViewController? {
        get { panel.contentViewController }
        set {
            if let frameObserver {
                NotificationCenter.default.removeObserver(frameObserver)
                self.frameObserver = nil
            }
            let promoting = isShown && panel.contentViewController is PanelHost<MusicPreview>
                && newValue is PanelHost<ActivityPanel>
            let previousWidth = panel.frame.width
            panel.contentViewController = newValue
            guard let view = newValue?.view else { return }
            view.wantsLayer = true
            view.layer?.cornerRadius = newValue is PanelHost<MusicPreview> ? 0 : 28
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = !(newValue is PanelHost<MusicPreview>)
            view.postsFrameChangedNotifications = true
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: view,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resizeKeepingTopEdge()
                }
            }
            if isShown { resizeKeepingTopEdge() }
            if promoting && animates && panel.frame.width > previousWidth {
                reveal.expand(fromWidth: previousWidth, toWidth: panel.frame.width)
                requestFrames?()
            }
        }
    }

    init() {
        panel = ActivityPopoverPanel(
            contentRect: NSRect(x: 0, y: 0, width: 358, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle]
        panel.isMovableByWindowBackground = false
    }

    deinit {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
    }

    func show(relativeTo rect: NSRect, of view: NSView, preferredEdge: NSRectEdge) {
        guard let window = view.window else { return }
        anchorView = view
        // The item can grow leftward while the panel is open. Keep the
        // original anchor so timer updates never move controls under the mouse.
        anchorCenter = window.convertToScreen(view.convert(rect, to: nil)).midX
        topEdge = window.frame.minY - 4
        guard let targetFrame = targetFrame(for: view) else { return }

        isShown = true
        // The diagnostic harness drives its own clicks. Outside clicks in
        // unrelated apps must not dismiss the temporary panel mid-assertion.
        if !(CommandLine.arguments.contains("--check-activities") && CommandLine.arguments.contains("--check-popover")) {
            installMonitors()
        }

        panel.setFrame(targetFrame, display: false)
        reveal.align(center: anchorCenter, frame: targetFrame)
        reveal.begin(open: true, animated: animates)
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        if reveal.running { requestFrames?() }
    }

    func bringForward() {
        guard isShown else { return }
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func performClose(_ sender: Any?) {
        guard isShown else { return }
        isShown = false
        panel.ignoresMouseEvents = true
        removeMonitors()
        onWillClose?()
        reveal.begin(open: false, animated: animates && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if reveal.running { requestFrames?() } else { finishClosing() }
    }

    func advance(at now: Double, finish: Bool) {
        guard reveal.running else { return }
        reveal.advance(at: now, finish: finish)
        if !isShown && !reveal.running { finishClosing() }
    }

    private func finishClosing() {
        panel.orderOut(nil)
        onDidClose?()
    }

    func resizeKeepingTopEdge() {
        guard isShown, let anchorView, let nextFrame = targetFrame(for: anchorView) else { return }
        guard panel.frame != nextFrame else { return }
        reveal.align(center: anchorCenter, frame: nextFrame)
        // SwiftUI already animates content size. Animating the window as
        // well would feed every intermediate frame back into this observer
        // and start overlapping live-resize passes in NSHostingView.
        panel.setFrame(nextFrame, display: true)
    }

    private func targetFrame(for view: NSView) -> NSRect? {
        guard let anchorWindow = view.window else { return nil }
        let size = contentViewController?.view.fittingSize ?? CGSize(width: 358, height: 420)
        let fit = CGSize(width: ceil(size.width), height: ceil(size.height))
        guard fit.width > 0, fit.height > 0 else { return nil }
        let screenFrame = (anchorWindow.screen ?? NSScreen.main)?.visibleFrame ?? NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(round(anchorCenter - fit.width / 2), screenFrame.minX + 10), screenFrame.maxX - fit.width - 10)
        let y = round(topEdge - fit.height)
        return NSRect(x: x, y: y, width: fit.width, height: fit.height)
    }

    private func anchorContainsCursor() -> Bool {
        guard let anchorView, let anchorWindow = anchorView.window else { return false }
        return anchorWindow.frame.contains(NSEvent.mouseLocation)
    }

    private func installMonitors() {
        removeMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isShown else { return }
                let point = NSEvent.mouseLocation
                if self.shouldStayOpen?() == true { return }
                if !self.panel.frame.contains(point) && !self.anchorContainsCursor() {
                    self.performClose(nil)
                }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                if self?.panel.isKeyWindow == true,
                   event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command,
                   event.charactersIgnoringModifiers?.lowercased() == "v" {
                    if !event.isARepeat { self?.onPaste?() }
                    return true
                }
                if event.keyCode == 53, let self, self.isShown {
                    self.performClose(nil)
                    return true
                }
                return false
            }
            return consumed ? nil : event
        }
    }

    private func removeMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
