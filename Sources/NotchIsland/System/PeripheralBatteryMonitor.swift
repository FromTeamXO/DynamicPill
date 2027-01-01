import Combine
import Foundation
import IOKit

struct PeripheralBattery: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Equatable, Sendable {
        case mouse
        case keyboard
        case trackpad
        case other

        var symbol: String {
            switch self {
            case .mouse: return "computermouse.fill"
            case .keyboard: return "keyboard.fill"
            case .trackpad: return "rectangle.and.hand.point.up.left.fill"
            case .other: return "dot.radiowaves.left.and.right"
            }
        }
    }

    let id: String
    let name: String
    let percentage: Int
    let kind: Kind
}

@MainActor
final class PeripheralBatteryMonitor: ObservableObject {
    @Published private(set) var peripherals: [PeripheralBattery] = []
    @Published private(set) var lowBatteryAlerts: [PeripheralBattery] = []
    @Published private(set) var isMonitoring = false

    var lowThreshold: Int = 20 {
        didSet { lowThreshold = min(max(lowThreshold, 5), 50) }
    }

    private let entriesProvider: () -> [[String: Any]]
    private var alertedIDs = Set<String>()
    nonisolated(unsafe) private var pollTimer: Timer?

    init(entriesProvider: @escaping () -> [[String: Any]] = PeripheralBatteryMonitor.readIORegistryEntries) {
        self.entriesProvider = entriesProvider
    }

    deinit {
        pollTimer?.invalidate()
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard enabled != isMonitoring else { return }
        isMonitoring = enabled
        if enabled {
            refresh()
            startPolling()
        } else {
            stopPolling()
        }
    }

    func refresh() {
        let found = Self.parseDevices(from: entriesProvider())
        peripherals = found

        let currentIDs = Set(found.map(\.id))
        alertedIDs.formIntersection(currentIDs)

        var newAlerts: [PeripheralBattery] = []
        for device in found {
            if device.percentage <= lowThreshold {
                if alertedIDs.insert(device.id).inserted {
                    newAlerts.append(device)
                }
            } else if device.percentage > lowThreshold + 5 {
                alertedIDs.remove(device.id)
            }
        }
        lowBatteryAlerts = newAlerts
    }

    static func parseDevices(from entries: [[String: Any]]) -> [PeripheralBattery] {
        var result: [PeripheralBattery] = []
        var seenIDs = Set<String>()

        for entry in entries {
            guard let rawPercent = entry["BatteryPercent"] as? NSNumber else { continue }
            let percent = rawPercent.intValue
            guard (0...100).contains(percent) else { continue }

            let rawName = (entry["Product"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawName.isEmpty else { continue }

            let rawID = [
                entry["SerialNumber"] as? String,
                entry["DeviceAddress"] as? String,
                entry["Address"] as? String
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })

            let id = rawID ?? rawName.lowercased()
            guard seenIDs.insert(id).inserted else { continue }

            result.append(PeripheralBattery(
                id: id,
                name: rawName,
                percentage: percent,
                kind: classify(name: rawName)
            ))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func classify(name: String) -> PeripheralBattery.Kind {
        let lower = name.lowercased()
        if lower.contains("mouse") { return .mouse }
        if lower.contains("trackpad") { return .trackpad }
        if lower.contains("keyboard") { return .keyboard }
        return .other
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    nonisolated private static func readIORegistryEntries() -> [[String: Any]] {
        var entries: [[String: Any]] = []
        let classNames = ["AppleHSBluetoothDevice", "AppleDeviceManagementHIDEventService"]

        for className in classNames {
            guard let matching = IOServiceMatching(className) else { continue }
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }

            while case let service = IOIteratorNext(iterator), service != 0 {
                defer { IOObjectRelease(service) }
                var props: Unmanaged<CFMutableDictionary>?
                guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                      let dict = props?.takeRetainedValue() as? [String: Any],
                      dict["BatteryPercent"] != nil else {
                    continue
                }
                entries.append(dict)
            }
        }

        return entries
    }
}
