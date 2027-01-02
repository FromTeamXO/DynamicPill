import AppKit
import Combine
import CoreMediaIO
import SwiftUI

enum ActivityTab: String, CaseIterable, Identifiable {
    case music
    case fileTray
    case clock
    case tools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: return "Music"
        case .fileTray: return "File Tray"
        case .clock: return "Clock"
        case .tools: return "Tools"
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .fileTray: return "tray.and.arrow.down"
        case .clock: return "timer"
        case .tools: return "square.grid.2x2"
        }
    }

    var moduleID: WorkspaceModuleID? {
        switch self {
        case .music: return .music
        case .fileTray: return .fileTray
        case .clock: return .clock
        case .tools: return nil
        }
    }

    init?(moduleID: WorkspaceModuleID) {
        switch moduleID {
        case .music: self = .music
        case .fileTray: self = .fileTray
        case .clock: self = .clock
        default: return nil
        }
    }
}

@MainActor
final class ActivityModel: ObservableObject {
    let media: MediaRemoteController
    let lyrics: LyricsController
    let airDrop = AirDropController()
    let receipts: AirDropReceipts
    let tray: DropTrayManager
    let battery = BatteryMonitor()
    let clock = ClockActivity()
    let clockControls = ClockControls()
    let hud = SystemHUDMonitor()
    let keepAwake = KeepAwakeController()
    let audioOutputs = AudioOutputSwitcher()
    let peripherals = PeripheralBatteryMonitor()
    let systemStats = SystemStatsReader()
    let m3: WorkspaceM3Settings
    let clipboard = ClipboardHistoryManager()
    let screenshots: ScreenshotWatcher
    let volumes = VolumeMountMonitor()
    let meetingKit = MeetingSurvivalController()
    let snippets: SnippetsAndLauncherStore
    let updater: UpdateManager
    let workspace: WorkspacePreferences
    let teleprompter: TeleprompterController
    let focusTimer: FocusTimerController
    let scratchpad: ScratchpadStore
    let shortcuts: ShortcutsRunner
    let cleaningLock: KeyboardCleaningLock
    let calendar: CalendarUpcomingController
    let cameraMirror: CameraMirrorController
    let windowSnapper: WindowSnapper
    let aiUsage: AIUsageTracker
    let developerAPI: LocalDeveloperAPI
    let reminders: RemindersController
    let keystrokeHUD: KeystrokeHUDController
    let terminal: NotchTerminalController
    let cameraGuard: CameraGuardController
    let idleAnimation: IdleNotchAnimationStore
    let menuBarSeparator: MenuBarSeparatorController
    let systemPulse: SystemPulseController
    let screenCapture: ScreenCaptureController
    let quietHours: FocusQuietHoursController
    let windowDragSnap: WindowDragSnapMonitor
    let haptics: HapticFeedbackManager
    let localization: LocalizationSettings
    let settingsTheme: SettingsThemeStore
    let multiTap: MultiTapController
    let globalAudioOutput: GlobalAudioOutputMonitor
    let meetingStudio = LiveMeetingStudioController()
    var isAnyToolPresented: Bool {
        teleprompter.isVisible || focusTimer.isRunning || cleaningLock.isLocked || cameraMirror.isOpen || terminal.isRunning || keystrokeHUD.isEnabled
    }
    @Published private(set) var compact = PillState()
    @Published var selectedTab: ActivityTab = .music
    @Published var showSettings = false
    @Published var showBattery = false
    @Published var isFullscreenHidden = false
    @Published var isDragActive = false
    @Published var isCommandEntryActive = false
    private var cancellables = Set<AnyCancellable>()
    let buds = GalaxyBuds()
    private var headphoneMonitor: HeadphoneMonitor?
    private var headphone: HeadphoneConnection?
    private var dismissHeadphone: Task<Void, Never>?
    private var notice: BriefStatus?
    @Published private(set) var activeNoticeCategory: AlertCategory?
    private(set) var activeNoticeModule: WorkspaceModuleID?
    private var dismissNotice: Task<Void, Never>?
    nonisolated(unsafe) private var cameraGuardPollTimer: Timer?
    private var batteryBanner: BatteryBanner?
    private var dismissBatteryBanner: Task<Void, Never>?
    @Published private(set) var alwaysShowBattery = false
    @Published private(set) var lyricsEnabled = true
    var onLyricsPinChanged: ((Bool) -> Void)?
    var onPreviewLiquidReveal: (() -> Void)?
    var onOpenCommandPalette: (() -> Void)?
    var onDismissActiveHost: (() -> Void)?
    var onRequestQuit: (() -> Void)?
    var hasAvailableUpdate: Bool { updater.isUpdateReadyToPrompt }
    private var iconsOnly: Bool
    private let defaults: UserDefaults?
    private var queued = false

    init(defaults: UserDefaults? = .standard, trayDirectory: URL? = nil, media: MediaRemoteController = MediaRemoteController()) {
        self.tray = DropTrayManager(directory: trayDirectory)
        self.defaults = defaults
        self.media = media
        self.lyrics = LyricsController(media: media)
        self.receipts = AirDropReceipts(defaults: defaults)
        self.updater = UpdateManager(defaults: defaults, startAutoCheck: defaults != nil)
        self.workspace = WorkspacePreferences(defaults: defaults)
        self.m3 = WorkspaceM3Settings(defaults: defaults)
        self.snippets = SnippetsAndLauncherStore(defaults: defaults)
        if defaults == nil {
            let testDir = trayDirectory ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("dp-test-tools-\(UUID().uuidString)", isDirectory: true)
            self.teleprompter = TeleprompterController(storageURL: testDir.appendingPathComponent("teleprompter.json"))
            self.focusTimer = FocusTimerController(storageURL: testDir.appendingPathComponent("focus-history.json"))
            self.scratchpad = ScratchpadStore(storageURL: testDir.appendingPathComponent("scratchpad.json"))
            self.shortcuts = ShortcutsRunner(defaults: nil)
            self.cleaningLock = KeyboardCleaningLock(installTap: false)
            self.calendar = CalendarUpcomingController(defaults: nil, autoReadSystemStatus: false)
            self.cameraMirror = CameraMirrorController(startHardware: false)
            self.windowSnapper = WindowSnapper()
            self.aiUsage = AIUsageTracker(homeDirectory: testDir.appendingPathComponent("home", isDirectory: true), defaults: nil)
            self.developerAPI = LocalDeveloperAPI(defaults: nil)
            self.reminders = RemindersController(defaults: nil, autoReadSystemStatus: false)
            self.keystrokeHUD = KeystrokeHUDController(defaults: nil, installMonitors: false)
            self.terminal = NotchTerminalController()
            self.cameraGuard = CameraGuardController(defaults: nil)
            self.idleAnimation = IdleNotchAnimationStore(defaults: nil)
            self.menuBarSeparator = MenuBarSeparatorController(defaults: nil, installStatusItems: false)
            self.systemPulse = SystemPulseController()
            self.screenCapture = ScreenCaptureController(outputDirectory: testDir.appendingPathComponent("captures", isDirectory: true))
            self.quietHours = FocusQuietHoursController(defaults: nil)
            self.windowDragSnap = WindowDragSnapMonitor(defaults: nil, installMonitors: false)
            self.haptics = HapticFeedbackManager(defaults: nil)
            self.localization = LocalizationSettings(defaults: nil)
            self.settingsTheme = SettingsThemeStore(defaults: nil)
            self.multiTap = MultiTapController(defaults: nil)
            self.globalAudioOutput = GlobalAudioOutputMonitor(observeSystem: false)
        } else {
            self.teleprompter = TeleprompterController()
            self.focusTimer = FocusTimerController()
            self.scratchpad = ScratchpadStore()
            self.shortcuts = ShortcutsRunner(defaults: defaults)
            self.cleaningLock = KeyboardCleaningLock()
            self.calendar = CalendarUpcomingController(defaults: defaults)
            self.cameraMirror = CameraMirrorController()
            self.windowSnapper = WindowSnapper()
            self.aiUsage = AIUsageTracker()
            self.developerAPI = LocalDeveloperAPI(defaults: defaults)
            self.reminders = RemindersController(defaults: defaults)
            self.keystrokeHUD = KeystrokeHUDController(defaults: defaults)
            self.terminal = NotchTerminalController()
            self.cameraGuard = CameraGuardController(defaults: defaults)
            self.idleAnimation = IdleNotchAnimationStore(defaults: defaults)
            self.menuBarSeparator = MenuBarSeparatorController(defaults: defaults)
            self.systemPulse = SystemPulseController()
            self.screenCapture = ScreenCaptureController()
            self.quietHours = FocusQuietHoursController(defaults: defaults)
            self.windowDragSnap = WindowDragSnapMonitor(defaults: defaults)
            self.haptics = HapticFeedbackManager(defaults: defaults)
            self.localization = LocalizationSettings(defaults: defaults)
            self.settingsTheme = SettingsThemeStore(defaults: defaults)
            self.multiTap = MultiTapController(defaults: defaults)
            self.globalAudioOutput = GlobalAudioOutputMonitor(observeSystem: true)
        }
        let trayRef = self.tray
        var screenshotNotifier: (@MainActor (URL) -> Void)?
        self.screenshots = ScreenshotWatcher { url in
            screenshotNotifier?(url)
        }
        alwaysShowBattery = defaults?.bool(forKey: "alwaysShowBattery") ?? workspace.alwaysShow(.power)
        if let defaults, defaults.object(forKey: "lyricsEnabled") != nil {
            lyricsEnabled = defaults.bool(forKey: "lyricsEnabled")
        } else {
            lyricsEnabled = workspace.isEnabled(.lyrics)
        }
        iconsOnly = defaults?.bool(forKey: "iconsOnly") ?? false
        screenshotNotifier = { [weak self] url in
            _ = trayRef.addFiles(urls: [url])
            self?.showBriefNotice("Screenshot staged", symbol: "camera.viewfinder", color: .cyan, category: .downloads, module: .fileTray)
        }

        for updates in [clock.objectWillChange, media.objectWillChange,
                        airDrop.objectWillChange, receipts.objectWillChange, battery.objectWillChange,
                        updater.objectWillChange, workspace.objectWillChange, clockControls.objectWillChange,
                        keepAwake.objectWillChange, audioOutputs.objectWillChange, peripherals.objectWillChange,
                        volumes.objectWillChange, meetingKit.objectWillChange] {
            updates.sink { [weak self] in self?.scheduleRefresh() }.store(in: &cancellables)
        }
        m3.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { [weak self] in
                self?.syncM3Settings()
            }
        }.store(in: &cancellables)
        volumes.$latestAlert.compactMap { $0 }.sink { [weak self] volume in
            self?.showBriefNotice("Mounted \(volume.name)", symbol: "externaldrive.fill", color: .cyan, seconds: 3.0, category: .usbMounts, module: nil)
        }.store(in: &cancellables)
        receipts.$latestDownload.compactMap { $0 }.sink { [weak self] url in
            self?.showBriefNotice("Downloaded \(url.lastPathComponent)", symbol: "arrow.down.circle.fill", color: .green, seconds: 3.0, category: .downloads, module: .fileTray)
        }.store(in: &cancellables)
        workspace.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { [weak self] in
                self?.syncWorkspaceSettings()
            }
        }.store(in: &cancellables)
        battery.$peekEvent.compactMap { $0 }.sink { [weak self] event in
            guard let self else { return }
            guard self.workspace.shouldShowTransientAlert(
                for: .power,
                isFullscreenHidden: self.isFullscreenHidden,
                isDragActive: self.isDragActive,
                isCommandEntryActive: self.isCommandEntryActive
            ) else { return }
            switch event.kind {
            case .charging, .full:
                self.showBatteryBanner(.init(kind: .connected, percentage: event.percentage), seconds: 2.4)
            case .unplugged:
                self.showBatteryBanner(.init(kind: .disconnected, percentage: event.percentage), seconds: 1.9)
            case .low:
                self.show(BriefStatus(symbol: "bolt.fill", text: "Low battery · \(event.percentage)%", color: .red), seconds: 3, category: .battery, module: .power)
            }
        }.store(in: &cancellables)
        hud.$activeHUD.compactMap { $0 }.sink { [weak self] hud in
            guard let self else { return }
            guard self.workspace.shouldShowTransientAlert(
                for: .systemHUD,
                isFullscreenHidden: self.isFullscreenHidden,
                isDragActive: self.isDragActive,
                isCommandEntryActive: self.isCommandEntryActive
            ) else { return }
            let status: BriefStatus
            switch hud {
            case let .volume(value, muted):
                status = BriefStatus(symbol: muted || value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                     text: muted ? "Muted" : "\(Int((value * 100).rounded()))%", color: .white)
            case .brightness(let value):
                status = BriefStatus(symbol: "sun.max.fill", text: "\(Int((value * 100).rounded()))%", color: .yellow)
            }
            self.show(status, seconds: 1.6, category: nil, module: .systemHUD)
        }.store(in: &cancellables)
        hud.$capsLockEvent.compactMap { $0 }.sink { [weak self] isOn in
            guard let self else { return }
            guard self.workspace.shouldShowTransientAlert(
                for: .systemHUD,
                isFullscreenHidden: self.isFullscreenHidden,
                isDragActive: self.isDragActive,
                isCommandEntryActive: self.isCommandEntryActive
            ) else { return }
            self.show(BriefStatus(
                symbol: "capslock.fill",
                text: isOn ? "Caps On" : "Caps Off",
                color: isOn ? .yellow : .secondary
            ), seconds: 1.5, category: nil, module: .systemHUD)
        }.store(in: &cancellables)
        peripherals.$lowBatteryAlerts.filter { !$0.isEmpty }.sink { [weak self] alerts in
            guard let self, let first = alerts.first else { return }
            guard self.workspace.shouldShowTransientAlert(
                for: .power,
                isFullscreenHidden: self.isFullscreenHidden,
                isDragActive: self.isDragActive,
                isCommandEntryActive: self.isCommandEntryActive
            ) else { return }
            self.show(BriefStatus(
                symbol: "battery.25",
                text: "\(first.name) \(first.percentage)%",
                color: .orange
            ), seconds: 3.5, category: .battery, module: .power)
        }.store(in: &cancellables)
        if defaults != nil {
            buds.received = { [weak self] name, value in
                guard self?.headphone?.name == name else { return }
                self?.showConnection(.init(name: name, battery: value))
            }
            headphoneMonitor = HeadphoneMonitor(buds: buds) { [weak self] in self?.showConnection($0) }
        }
        focusTimer.onComplete = { [weak self] mode, durationSeconds in
            let span = durationSeconds >= 60 ? "\(durationSeconds / 60)m" : "\(durationSeconds)s"
            self?.showBriefNotice(
                "\(mode.title) complete · \(span)",
                symbol: "timer",
                color: PremiumPalette.amber,
                seconds: 3.5,
                category: .focusTimer,
                module: .clock
            )
        }
        shortcuts.onStatus = { [weak self] message, isError in
            self?.showBriefNotice(
                message,
                symbol: isError ? "exclamationmark.triangle.fill" : "bolt.fill",
                color: isError ? PremiumPalette.rose : PremiumPalette.sage,
                seconds: 2.5,
                category: .shortcuts,
                module: nil
            )
        }
        developerAPI.onNotification = { [weak self] notif in
            let text = notif.subtitle.map { "\(notif.title) · \($0)" } ?? notif.title
            self?.showBriefNotice(
                text,
                symbol: notif.symbol,
                color: PremiumPalette.pearl,
                seconds: notif.duration,
                category: nil,
                module: nil
            )
        }
        if defaults != nil {
            globalAudioOutput.start()
            meetingKit.$isMicActive
                .combineLatest(meetingKit.$isCameraActive)
                .sink { [weak self] micActive, cameraActive in
                    guard let self else { return }
                    var activeIDs: [String] = []
                    if let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
                        activeIDs.append(frontmost)
                    }
                    for app in NSWorkspace.shared.runningApplications {
                        if let id = app.bundleIdentifier, !activeIDs.contains(id) {
                            activeIDs.append(id)
                        }
                    }
                    self.meetingStudio.ingestSensorState(
                        isMicActive: micActive,
                        isCameraActive: cameraActive,
                        activeBundleIDs: activeIDs
                    )
                }
                .store(in: &cancellables)
        }
        if defaults != nil && developerAPI.isEnabled {
            developerAPI.start()
        }
        meetingKit.$isCameraActive
            .removeDuplicates()
            .sink { [weak self] active in
                guard let self, self.meetingKit.isMonitoring else { return }
                self.cameraGuard.ingestCameraState(isActive: active)
            }
            .store(in: &cancellables)
        cameraGuard.$isEnabled
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.syncCameraGuardSensor()
            }
            .store(in: &cancellables)
        cameraGuard.onCameraStateChange = { [weak self] active in
            guard active else { return }
            self?.showBriefNotice(
                "Camera active",
                symbol: "camera.fill",
                color: PremiumPalette.sage,
                seconds: 3.0,
                category: .cameraGuard,
                module: nil
            )
        }
        screenCapture.onStatus = { [weak self] message, isError in
            self?.showBriefNotice(
                message,
                symbol: isError ? "exclamationmark.triangle.fill" : "camera.viewfinder",
                color: isError ? PremiumPalette.rose : PremiumPalette.sage,
                seconds: 2.5,
                category: .downloads,
                module: .fileTray
            )
        }
        windowDragSnap.onHoverZoneChanged = { [weak self] zone in
            guard let self, zone != nil else { return }
            guard !self.quietHours.shouldSuppressAlert(priority: .normal) else { return }
            self.haptics.perform(.alignment)
        }
        windowDragSnap.onSnapRequested = { [weak self] zone in
            _ = self?.windowSnapper.snapFrontmostWindow(to: zone)
        }
        syncWorkspaceSettings()
        syncM3Settings()
        refresh()
    }

    func syncM3Settings() {
        guard defaults != nil else {
            clipboard.setMonitoringEnabled(false)
            screenshots.setEnabled(false)
            receipts.setRegularDownloadsEnabled(false)
            volumes.setMonitoringEnabled(false)
            meetingKit.setMonitoringEnabled(false)
            return
        }
        clipboard.setMonitoringEnabled(m3.clipboardHistoryEnabled)
        screenshots.setEnabled(m3.screenshotAutoStageEnabled)
        receipts.setRegularDownloadsEnabled(m3.downloadAlertsEnabled)
        volumes.setMonitoringEnabled(m3.usbMountAlertsEnabled)
        meetingKit.setMonitoringEnabled(m3.meetingKitEnabled)
        syncCameraGuardSensor()
    }

    private func syncCameraGuardSensor() {
        let needsStandaloneSensor = defaults != nil && cameraGuard.isEnabled && !m3.meetingKitEnabled
        if needsStandaloneSensor {
            guard cameraGuardPollTimer == nil else { return }
            cameraGuard.ingestCameraState(isActive: Self.isAnyCameraRunning())
            cameraGuardPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.cameraGuard.isEnabled, !self.m3.meetingKitEnabled else { return }
                    self.cameraGuard.ingestCameraState(isActive: Self.isAnyCameraRunning())
                }
            }
        } else {
            cameraGuardPollTimer?.invalidate()
            cameraGuardPollTimer = nil
            if defaults != nil && cameraGuard.isEnabled && m3.meetingKitEnabled {
                cameraGuard.ingestCameraState(isActive: meetingKit.isCameraActive)
            }
        }
    }

    private static func isAnyCameraRunning() -> Bool {
        var dataSize: UInt32 = 0
        var dataUsed: UInt32 = 0
        var camAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &camAddr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return false
        }
        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &camAddr, 0, nil, dataSize, &dataUsed, &devices) == noErr else {
            return false
        }
        var runAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let runSize = UInt32(MemoryLayout<UInt32>.size)
        for device in devices {
            var running: UInt32 = 0
            var runUsed: UInt32 = 0
            if CMIOObjectGetPropertyData(device, &runAddr, 0, nil, runSize, &runUsed, &running) == noErr, running != 0 {
                return true
            }
        }
        return false
    }

    func pickColor() {
        ColorEyedropper.pickAndCopy { [weak self] hex in
            guard let hex else { return }
            self?.showBriefNotice("Copied \(hex)", symbol: "eyedropper", color: .cyan, category: nil, module: nil)
        }
    }

    func showBriefNotice(
        _ text: String,
        symbol: String,
        color: Color,
        seconds: Double = 2.5,
        category: AlertCategory? = nil,
        module: WorkspaceModuleID? = nil
    ) {
        show(BriefStatus(symbol: symbol, text: text, color: color), seconds: seconds, category: category, module: module)
    }

    func syncWorkspaceSettings() {
        battery.fullChargeThreshold = workspace.fullChargeThreshold
        battery.lowBatterySoundEnabled = workspace.lowBatterySoundEnabled
        hud.capsLockHUDEnabled = workspace.capsLockHUDEnabled
        peripherals.lowThreshold = workspace.lowPeripheralBatteryThreshold
        guard defaults != nil else {
            media.setMonitoringEnabled(false)
            hud.setMonitoringEnabled(false)
            peripherals.setMonitoringEnabled(false)
            audioOutputs.setMonitoringEnabled(false)
            return
        }
        media.setMonitoringEnabled(workspace.isEnabled(.music))
        hud.setMonitoringEnabled(workspace.isEnabled(.systemHUD))
        peripherals.setMonitoringEnabled(workspace.isEnabled(.power))
        audioOutputs.setMonitoringEnabled(workspace.isEnabled(.music) || workspace.isEnabled(.systemHUD))
    }

    func shutdown() {
        meetingStudio.reset()
        cameraGuardPollTimer?.invalidate()
        cameraGuardPollTimer = nil
        multiTap.cancelPending()
        globalAudioOutput.stop()
        windowDragSnap.stop()
        menuBarSeparator.stop()
        systemPulse.stop()
        keystrokeHUD.stop()
        terminal.stop()
        cameraMirror.close()
        developerAPI.stop()
        cleaningLock.unlock()
        teleprompter.hide()
        scratchpad.saveNow()
        keepAwake.release()
        meetingKit.restoreMuteIfNeeded()
        meetingKit.setMonitoringEnabled(false)
        clipboard.setMonitoringEnabled(false)
        screenshots.setEnabled(false)
        volumes.setMonitoringEnabled(false)
        peripherals.setMonitoringEnabled(false)
        audioOutputs.setMonitoringEnabled(false)
        hud.setMonitoringEnabled(false)
        media.setMonitoringEnabled(false)
    }

    func showRunningInNotchNotice() {
        showBriefNotice("Running in notch", symbol: "rectangle.topthird.inset.filled", color: .cyan, seconds: 2.5)
    }

    func showConnection(_ connection: HeadphoneConnection?) {
        dismissHeadphone?.cancel()
        if let connection, connection.name == buds.name, let value = buds.levels?.lowest {
            headphone = .init(name: connection.name, battery: value)
        } else {
            headphone = connection
        }
        refresh()
        guard connection != nil else { return }
        dismissHeadphone = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.headphone = nil
            self?.refresh()
        }
    }

    private func scheduleRefresh() {
        guard !queued else { return }
        queued = true
        DispatchQueue.main.async { [weak self] in
            self?.queued = false
            self?.refresh()
        }
    }

    func collapseSubpanels() {
        showSettings = false
        showBattery = false
        if lyrics.isPanelOpen { lyrics.isPanelOpen = false }
        if lyrics.isPinned {
            lyrics.isPinned = false
            onLyricsPinChanged?(false)
        }
    }

    func setIdleBattery(_ enabled: Bool) {
        alwaysShowBattery = enabled
        defaults?.set(enabled, forKey: "alwaysShowBattery")
        workspace.setAlwaysShow(enabled, for: .power)
        refresh()
    }

    func setLyricsEnabled(_ enabled: Bool) {
        lyricsEnabled = enabled
        defaults?.set(enabled, forKey: "lyricsEnabled")
        workspace.setEnabled(enabled, for: .lyrics)
        if !enabled {
            closeLyrics()
        }
        refresh()
    }

    func selectTab(_ tab: ActivityTab) {
        selectedTab = tab
        if tab != .music {
            closeLyrics()
        }
        showSettings = false
        showBattery = false
    }

    func toggleLyrics() {
        guard lyricsEnabled else { return }
        if lyrics.isPanelOpen {
            closeLyrics()
        } else {
            selectedTab = .music
            showSettings = false
            showBattery = false
            lyrics.isPanelOpen = true
        }
    }

    func closeLyrics() {
        lyrics.isPanelOpen = false
        if lyrics.isPinned {
            lyrics.isPinned = false
            onLyricsPinChanged?(false)
        }
    }

    func toggleLyricsPin() {
        lyrics.isPinned.toggle()
        onLyricsPinChanged?(lyrics.isPinned)
    }

    func setIconsOnly(_ enabled: Bool) {
        iconsOnly = enabled
        defaults?.set(enabled, forKey: "iconsOnly")
        refresh()
    }

    private func show(_ value: BriefStatus, seconds: Double, category: AlertCategory? = nil, module: WorkspaceModuleID? = nil) {
        dismissNotice?.cancel()
        notice = value
        activeNoticeCategory = category
        activeNoticeModule = module
        refresh()
        dismissNotice = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.notice = nil
            self?.activeNoticeCategory = nil
            self?.activeNoticeModule = nil
            self?.refresh()
        }
    }

    private func showBatteryBanner(_ banner: BatteryBanner, seconds: Double) {
        dismissBatteryBanner?.cancel()
        batteryBanner = banner
        refresh()
        dismissBatteryBanner = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.batteryBanner = nil
            self?.refresh()
        }
    }

    func refresh() {
        media.cover.observe(media.state, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let playing = media.state.isPlaying && media.state.hasMedia
        let clockValue = clock.current
        let activeBattery = batteryBanner.map { banner in
            BatteryBanner(kind: banner.kind, percentage: battery.hasBattery ? battery.percentage : banner.percentage)
        }
        var next = PillState(title: playing ? media.state.title : "",
                             art: playing ? (media.state.artwork ?? media.state.sourceAppIcon) : nil,
                             accent: playing ? media.state.accentColor : .white,
                             timer: clockValue?.text,
                             paused: clockValue?.paused ?? false,
                             stopwatch: clockValue?.stopwatch ?? false,
                             powerConnected: activeBattery?.isConnected ?? false,
                             isCharging: battery.onExternalPower,
                             batteryBanner: activeBattery,
                             notice: notice, iconsOnly: iconsOnly)
        next.batteryPercent = battery.hasBattery ? battery.percentage : nil
        next.transfer = airDrop.status != nil || receipts.latest != nil
        next.playerCount = playing ? media.otherPlayers.filter { $0.isPlaying }.count + 1 : 0
        next.alwaysShowBattery = alwaysShowBattery
        next.transferStatus = airDrop.status ?? (receipts.latest != nil ? .complete : .active)
        next.timerFraction = clockValue?.fraction
        next.timerDuration = clockValue?.duration ?? 0
        next.timerSample = compact.timer == next.timer && compact.paused == next.paused && compact.timerDuration == next.timerDuration
            ? compact.timerSample : ProcessInfo.processInfo.systemUptime
        if let headphone {
            // Leave the player, clock and tray models untouched during the banner.
            next = PillState(mic: next.mic, camera: next.camera, iconsOnly: iconsOnly)
            next.headphone = headphone
        }
        if compact != next { compact = next }
    }
}
