import CoreAudio
import Foundation

struct HeadphoneConnection: Equatable, Sendable {
    let name: String
    let battery: Int?
    var details: BudsLevels? = nil

    var symbol: String {
        let model = name.lowercased().filter { $0.isLetter || $0.isNumber }
        if model.contains("airpodsmax") { return "airpodsmax" }
        if model.contains("buds") || model.contains("airpodspro") { return "airpodspro" }
        return model.contains("airpods") ? "airpods" : "headphones"
    }

    var lowBattery: Bool { battery.map { $0 <= 20 } ?? false }

    var label: String {
        "\(name) connected" + (battery.map { ", battery \($0)%" } ?? "")
    }

    // Match a single connected device. Never attribute the case or another
    // accessory's charge to the headphones. Show the lower earbud reading.
    static func reading(_ data: Data, name: String, uid: String) -> HeadphoneConnection? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["SPBluetoothDataType"] as? [[String: Any]],
              let connected = rows.first?["device_connected"] as? [[String: [String: Any]]] else { return nil }
        let entries = connected.flatMap { Array($0) }
        let normalized = uid.lowercased().replacingOccurrences(of: "-", with: ":")
        let byAddress = entries.filter {
            guard let address = $0.value["device_address"] as? String, address.count == 17 else { return false }
            return normalized.contains(address.lowercased().replacingOccurrences(of: "-", with: ":"))
        }
        let matches = byAddress.isEmpty ? entries.filter { $0.key.localizedCaseInsensitiveCompare(name) == .orderedSame } : byAddress
        guard matches.count == 1, let match = matches.first else { return nil }
        let fields = match.value
        let displayName = match.key.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind = (fields["device_minorType"] as? String ?? "").lowercased()
        if kind.contains("speaker") || kind.contains("car audio") { return nil }
        func percent(_ key: String) -> Int? {
            guard let raw = fields[key] else { return nil }
            let text = String(describing: raw).trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "%")))
            guard let value = Int(text), (0...100).contains(value) else { return nil }
            return value
        }
        let levels = BudsLevels(left: percent("device_batteryLevelLeft"),
                                right: percent("device_batteryLevelRight"),
                                enclosure: percent("device_batteryLevelCase"),
                                main: percent("device_batteryLevelMain") ?? percent("device_batteryLevel"))
        return Self(name: displayName.isEmpty ? name : displayName, battery: levels.lowest,
                    details: levels.lowest == nil && levels.enclosure == nil ? nil : levels)
    }
}

@MainActor
final class HeadphoneMonitor {
    private var outputs: [String: String] = [:]
    private var debounce: Task<Void, Never>?
    private var lookup: Task<Void, Never>?
    private var active: String?
    private let show: (HeadphoneConnection?) -> Void
    nonisolated(unsafe) private var listener: AudioObjectPropertyListenerBlock?

    private nonisolated static var devices: AudioObjectPropertyAddress {
        .init(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    }

    private let buds: GalaxyBuds

    init(buds: GalaxyBuds, show: @escaping (HeadphoneConnection?) -> Void) {
        self.buds = buds
        self.show = show
        outputs = Self.bluetoothOutputs() ?? [:]
        buds.update(outputs)
        let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.schedule() }
        }
        var address = Self.devices
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, callback) == noErr {
            listener = callback
        }
    }

    deinit {
        debounce?.cancel()
        lookup?.cancel()
        if let listener {
            var address = Self.devices
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        }
    }

    private func schedule() {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func refresh() {
        guard let current = Self.bluetoothOutputs() else { return }
        let old = outputs
        outputs = current
        buds.update(current)
        if let active, current[active] == nil {
            lookup?.cancel()
            self.active = nil
            show(nil)
        }
        guard let (uid, name) = current.first(where: { old[$0.key] == nil && !old.values.contains($0.value) }) else { return }
        lookup?.cancel()
        active = uid
        show(HeadphoneConnection(name: name, battery: nil))
        // The battery panel already requests system information for this device.
        if buds.name == name && !buds.samsung { return }
        lookup = Task { [weak self] in
            for attempt in 0..<2 {
                if attempt > 0 { try? await Task.sleep(for: .milliseconds(900)) }
                guard !Task.isCancelled else { return }
                let result = try? await ProcessRunner.runAsync("/usr/sbin/system_profiler",
                    arguments: ["SPBluetoothDataType", "-json"], timeout: 3)
                guard !Task.isCancelled, self?.active == uid else { return }
                if let result, result.exitCode == 0,
                   let info = HeadphoneConnection.reading(result.stdout, name: name, uid: uid),
                   info.battery != nil {
                    self?.show(info)
                    return
                }
            }
        }
    }

    // Core Audio publishes output devices independently of the selected route.
    // No audio streams are opened and no Bluetooth scan runs while idle.
    private static func bluetoothOutputs() -> [String: String]? {
        var address = devices
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        if size == 0 { return [:] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size)/MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return nil }
        var result: [String: String] = [:]
        for id in ids {
            var kind: UInt32 = 0
            var n = UInt32(MemoryLayout<UInt32>.size)
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
            guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &kind) == noErr,
                  kind == kAudioDeviceTransportTypeBluetooth || kind == kAudioDeviceTransportTypeBluetoothLE else { continue }
            a.mSelector = kAudioDevicePropertyStreams
            a.mScope = kAudioObjectPropertyScopeOutput
            guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 else { continue }
            func string(_ selector: AudioObjectPropertySelector) -> String? {
                var property = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
                var value: Unmanaged<CFString>?
                var bytes = UInt32(MemoryLayout.size(ofValue: value))
                guard AudioObjectGetPropertyData(id, &property, 0, nil, &bytes, &value) == noErr else { return nil }
                return value?.takeRetainedValue() as String?
            }
            if let uid = string(kAudioDevicePropertyDeviceUID), let name = string(kAudioObjectPropertyName), !name.isEmpty {
                result[uid] = name
            }
        }
        return result
    }
}
