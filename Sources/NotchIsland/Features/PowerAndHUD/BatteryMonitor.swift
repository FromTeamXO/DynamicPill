import AppKit
import Combine
import Foundation
import IOKit.ps

enum EnergyMode: Int, CaseIterable, Sendable, Equatable {
    case automatic = 0
    case lowPower = 1
    case highPower = 2

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .lowPower: return "Low Power"
        case .highPower: return "High Power"
        }
    }

    var symbol: String {
        switch self {
        case .automatic: return "battery.75percent"
        case .lowPower: return "battery.25percent"
        case .highPower: return "bolt.batteryblock.fill"
        }
    }
}

struct EnergyConsumer: Identifiable, Equatable, Sendable {
    let id: pid_t
    let name: String
    let cpuPercent: Double
}

struct BatteryPeekEvent: Equatable {
    enum Kind: Equatable {
        case charging
        case unplugged
        case full
        case low
    }

    let id: UUID
    let kind: Kind
    let percentage: Int
}

@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var hasBattery: Bool = false
    @Published private(set) var percentage: Int = 100
    @Published private(set) var isCharging: Bool = false
    @Published private(set) var isPluggedIn: Bool = false
    @Published private(set) var peekEvent: BatteryPeekEvent?
    @Published private(set) var powerSourceLabel: String = "Battery"
    @Published private(set) var chargeStatusLabel: String = "On Battery"
    @Published private(set) var energyMode: EnergyMode = .automatic
    @Published private(set) var supportsHighPower: Bool = true
    @Published private(set) var isSwitchingEnergyMode: Bool = false
    @Published private(set) var energyModeError: String?
    @Published private(set) var significantEnergyApps: [EnergyConsumer] = []

    var fullChargeThreshold: Int = 100 {
        didSet { fullChargeThreshold = min(max(fullChargeThreshold, 80), 100) }
    }
    var lowBatterySoundEnabled: Bool = false

    nonisolated(unsafe) private var runLoopSource: CFRunLoopSource?
    nonisolated(unsafe) private var powerStateObserver: NSObjectProtocol?
    // The adapter remains connected during a charge hold or at full charge.
    var onExternalPower: Bool { hasBattery && (isPluggedIn || isCharging) }

    private var hasInitialized = false
    private var lastPluggedIn = false
    private var lastLowAlerted = false
    private var lastFullAlerted = false
    private var energyRefreshGeneration: UInt64 = 0
    nonisolated private static let appleScriptQueue = DispatchQueue(
        label: "com.notchisland.battery-monitor.applescript",
        qos: .userInitiated
    )

    init() {
        refresh(emitEvents: false)
        startObserving()
        refreshEnergyDetails()
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
        }
    }

    private func startObserving() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { ctx in
            guard let ctx else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in
                monitor.refresh(emitEvents: true)
            }
        }
        if let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshEnergyDetails()
            }
        }
    }

    func refresh(emitEvents: Bool) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            hasBattery = false
            return
        }

        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey] as? String
            guard type == kIOPSInternalBatteryType else { continue }

            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maxCap = max(desc[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let pct = min(max((current * 100) / maxCap, 0), 100)
            let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let powerState = desc[kIOPSPowerSourceStateKey] as? String
            let plugged = (powerState == kIOPSACPowerValue) || charging

            hasBattery = true
            percentage = pct
            isCharging = charging
            isPluggedIn = plugged
            powerSourceLabel = plugged ? "Power Adapter" : "Battery"
            let timeToFull = desc[kIOPSTimeToFullChargeKey] as? Int ?? -1
            let timeToEmpty = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
            chargeStatusLabel = Self.formatStatus(
                plugged: plugged,
                charging: charging,
                percentage: pct,
                timeToFullMinutes: timeToFull,
                timeToEmptyMinutes: timeToEmpty
            )

            if !hasInitialized {
                hasInitialized = true
                lastPluggedIn = plugged
                lastLowAlerted = pct <= 20
                lastFullAlerted = pct >= fullChargeThreshold && plugged
                return
            }

            guard emitEvents else { return }

            if plugged != lastPluggedIn {
                lastPluggedIn = plugged
                lastFullAlerted = pct >= fullChargeThreshold && plugged
                if plugged {
                    lastLowAlerted = false
                    peekEvent = BatteryPeekEvent(id: UUID(), kind: pct >= fullChargeThreshold ? .full : .charging, percentage: pct)
                } else {
                    peekEvent = BatteryPeekEvent(id: UUID(), kind: .unplugged, percentage: pct)
                }
                return
            }

            if plugged, pct >= fullChargeThreshold, !lastFullAlerted {
                lastFullAlerted = true
                peekEvent = BatteryPeekEvent(id: UUID(), kind: .full, percentage: pct)
            } else if !plugged, pct <= 20, !lastLowAlerted {
                lastLowAlerted = true
                if lowBatterySoundEnabled {
                    NSSound(named: "Glass")?.play()
                }
                peekEvent = BatteryPeekEvent(id: UUID(), kind: .low, percentage: pct)
            } else if pct > 22 {
                lastLowAlerted = false
            }
            return
        }

        hasBattery = false
    }

    static func formatStatus(
        plugged: Bool,
        charging: Bool,
        percentage: Int,
        timeToFullMinutes: Int,
        timeToEmptyMinutes: Int
    ) -> String {
        func formatMinutes(_ minutes: Int) -> String {
            let hrs = minutes / 60
            let mins = minutes % 60
            return hrs > 0 ? "\(hrs)h \(mins)m" : "\(mins)m"
        }

        if plugged {
            if percentage >= 100 && !charging { return "Fully Charged" }
            if charging {
                return timeToFullMinutes > 0
                    ? "Charging · \(formatMinutes(timeToFullMinutes)) until full"
                    : "Charging"
            }
            return "Connected · Not Charging"
        }
        return timeToEmptyMinutes > 0
            ? "\(formatMinutes(timeToEmptyMinutes)) remaining"
            : "On Battery"
    }

    static func parsePowerMode(from output: String) -> (mode: EnergyMode, supportsHighPower: Bool)? {
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("powermode") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if let last = parts.last, let code = Int(last), let mode = EnergyMode(rawValue: code) {
                    return (mode, true)
                }
            }
        }
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("lowpowermode") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if let last = parts.last, let code = Int(last) {
                    return (code == 1 ? .lowPower : .automatic, false)
                }
            }
        }
        return nil
    }

    func refreshEnergyDetails() {
        energyRefreshGeneration &+= 1
        let generation = energyRefreshGeneration
        let lowPowerEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
        Task { [weak self] in
            async let pmOutput = Self.runCommandAsync("/usr/bin/pmset", arguments: ["-g"])
            async let psOutput = Self.runCommandAsync("/bin/ps", arguments: ["-axo", "pid=,pcpu="])
            let (pm, ps) = await (pmOutput, psOutput)

            guard let self, self.energyRefreshGeneration == generation else { return }

            if let pm, let parsed = Self.parsePowerMode(from: pm) {
                self.energyMode = parsed.mode
                self.supportsHighPower = parsed.supportsHighPower
            } else {
                self.energyMode = lowPowerEnabled ? .lowPower : .automatic
            }

            if let ps {
                self.significantEnergyApps = Self.resolveSignificantEnergyApps(from: ps)
            }
        }
    }

    func setEnergyMode(_ mode: EnergyMode) {
        guard !isSwitchingEnergyMode, mode != energyMode else { return }
        isSwitchingEnergyMode = true
        energyModeError = nil
        let targetKey = supportsHighPower ? "powermode" : "lowpowermode"
        let targetValue = supportsHighPower ? mode.rawValue : (mode == .lowPower ? 1 : 0)

        Task { [weak self] in
            let errorMessage: String?
            if await Self.runCommandAsync("/usr/bin/sudo", arguments: ["-n", "/usr/bin/pmset", "-a", targetKey, "\(targetValue)"]) != nil {
                errorMessage = nil
            } else {
                errorMessage = await Self.runAdminEnergyModeScript(
                    targetKey: targetKey,
                    targetValue: targetValue
                )
            }

            guard let self else { return }
            self.isSwitchingEnergyMode = false

            if let errorMessage {
                if !errorMessage.localizedCaseInsensitiveContains("cancel") {
                    self.energyModeError = errorMessage
                }
            } else {
                self.energyMode = mode
                self.refreshEnergyDetails()
            }
        }
    }

    func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated private static func runCommandAsync(
        _ launchPath: String,
        arguments: [String],
        timeout: TimeInterval = 5
    ) async -> String? {
        guard let output = try? await ProcessRunner.runAsync(
            launchPath,
            arguments: arguments,
            timeout: timeout,
            maxOutputBytes: 1 * 1024 * 1024
        ), output.exitCode == 0 else {
            return nil
        }
        return String(decoding: output.stdout, as: UTF8.self)
    }

    nonisolated private static func runAdminEnergyModeScript(
        targetKey: String,
        targetValue: Int
    ) async -> String? {
        let scriptSource = "do shell script \"/usr/bin/pmset -a \(targetKey) \(targetValue)\" with administrator privileges"
        return await withCheckedContinuation { continuation in
            appleScriptQueue.async {
                var errorDict: NSDictionary?
                let script = NSAppleScript(source: scriptSource)
                let result = script?.executeAndReturnError(&errorDict)
                if result == nil {
                    let msg = errorDict?[NSAppleScript.errorMessage] as? String
                    continuation.resume(returning: msg ?? "Administrator permission needed to change Energy Mode.")
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func resolveSignificantEnergyApps(from psOutput: String) -> [EnergyConsumer] {
        let selfPid = ProcessInfo.processInfo.processIdentifier
        var cpuByPid: [pid_t: Double] = [:]
        for line in psOutput.components(separatedBy: .newlines) {
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 2,
                  let pid = pid_t(parts[0]),
                  let cpu = Double(parts[1]),
                  pid != selfPid,
                  cpu >= 18.0 else { continue }
            cpuByPid[pid] = cpu
        }
        guard !cpuByPid.isEmpty else { return [] }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> EnergyConsumer? in
                guard let cpu = cpuByPid[app.processIdentifier],
                      let name = app.localizedName, !name.isEmpty else { return nil }
                return EnergyConsumer(id: app.processIdentifier, name: name, cpuPercent: cpu)
            }
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(3)
            .map { $0 }
    }
}
