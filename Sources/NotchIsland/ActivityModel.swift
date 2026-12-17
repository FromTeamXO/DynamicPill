import AppKit
import Combine
import SwiftUI

@MainActor
final class ActivityModel: ObservableObject {
    let media: MediaRemoteController
    let sensors = SensorActivityMonitor()
    let airDrop = AirDropController()
    let receipts: AirDropReceipts
    let tray: DropTrayManager
    let battery = BatteryMonitor()
    let clock = ClockActivity()
    let clockControls = ClockControls()
    let hud = SystemHUDMonitor()
    @Published private(set) var compact = PillState()
    @Published var showSettings = false
    @Published var showBattery = false
    private var cancellables = Set<AnyCancellable>()
    private var notice: BriefStatus?
    private var dismissNotice: Task<Void, Never>?
    private var batteryBanner: BatteryBanner?
    private var dismissBatteryBanner: Task<Void, Never>?
    @Published private(set) var alwaysShowBattery = false
    private var iconsOnly: Bool
    private let defaults: UserDefaults?
    private var queued = false

    init(defaults: UserDefaults? = .standard, trayDirectory: URL? = nil, media: MediaRemoteController = MediaRemoteController()) {
        self.tray = DropTrayManager(directory: trayDirectory)
        self.defaults = defaults
        self.media = media
        self.receipts = AirDropReceipts(defaults: defaults)
        alwaysShowBattery = defaults?.bool(forKey: "alwaysShowBattery") ?? false
        iconsOnly = defaults?.bool(forKey: "iconsOnly") ?? false

        for updates in [clock.objectWillChange, media.objectWillChange, sensors.objectWillChange,
                        airDrop.objectWillChange, receipts.objectWillChange, battery.objectWillChange] {
            updates.sink { [weak self] in self?.scheduleRefresh() }.store(in: &cancellables)
        }
        battery.$peekEvent.compactMap { $0 }.sink { [weak self] event in
            switch event.kind {
            case .charging, .full:
                self?.showBatteryBanner(.init(kind: .connected, percentage: event.percentage), seconds: 2.4)
            case .unplugged:
                self?.showBatteryBanner(.init(kind: .disconnected, percentage: event.percentage), seconds: 1.9)
            case .low:
                self?.show(BriefStatus(symbol: "bolt.fill", text: "", color: .red), seconds: 3)
            }
        }.store(in: &cancellables)
        hud.$activeHUD.compactMap { $0 }.sink { [weak self] hud in
            let status: BriefStatus
            switch hud {
            case let .volume(value, muted):
                status = BriefStatus(symbol: muted || value == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                     text: muted ? "Muted" : "\(Int((value * 100).rounded()))%", color: .white)
            case .brightness(let value):
                status = BriefStatus(symbol: "sun.max.fill", text: "\(Int((value * 100).rounded()))%", color: .yellow)
            }
            self?.show(status, seconds: 1.6)
        }.store(in: &cancellables)
        refresh()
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
    }

    func setIdleBattery(_ enabled: Bool) {
        alwaysShowBattery = enabled
        defaults?.set(enabled, forKey: "alwaysShowBattery")
        refresh()
    }

    func setIconsOnly(_ enabled: Bool) {
        iconsOnly = enabled
        defaults?.set(enabled, forKey: "iconsOnly")
        refresh()
    }

    private func show(_ value: BriefStatus, seconds: Double) {
        dismissNotice?.cancel()
        notice = value
        refresh()
        dismissNotice = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.notice = nil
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
                             mic: sensors.isMicrophoneActive, camera: sensors.isCameraActive,
                             powerConnected: activeBattery?.isConnected ?? false,
                             isCharging: battery.onExternalPower,
                             batteryBanner: activeBattery,
                             notice: notice, iconsOnly: iconsOnly)
        next.batteryPercent = battery.hasBattery ? battery.percentage : nil
        next.transfer = airDrop.status != nil || receipts.latest != nil
        next.playerCount = playing ? media.otherPlayers.filter { $0.isPlaying }.count + 1 : 0
        next.alwaysShowBattery = alwaysShowBattery
        if notice?.symbol == "bolt.fill" && !playing && clockValue == nil && !next.hasPrivacy && !next.transfer {
            next.notice = nil
        }
        next.transferStatus = airDrop.status ?? (receipts.latest != nil ? .complete : .active)
        next.timerFraction = clockValue?.fraction
        next.timerDuration = clockValue?.duration ?? 0
        next.timerSample = compact.timer == next.timer && compact.paused == next.paused && compact.timerDuration == next.timerDuration
            ? compact.timerSample : ProcessInfo.processInfo.systemUptime
        if compact != next { compact = next }
    }
}
