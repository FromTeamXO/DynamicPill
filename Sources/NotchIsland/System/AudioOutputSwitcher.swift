import Combine
import CoreAudio
import Foundation

struct AudioOutputDevice: Identifiable, Equatable, Sendable {
    let id: AudioDeviceID
    let uid: String
    let name: String
    let transportType: UInt32
    let isDefault: Bool

    var isBuiltIn: Bool {
        transportType == kAudioDeviceTransportTypeBuiltIn
    }

    var symbol: String {
        let lower = name.lowercased()
        switch transportType {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if lower.contains("airpods max") { return "airpodsmax" }
            if lower.contains("airpods pro") || lower.contains("buds") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            if lower.contains("headphone") || lower.contains("beats") { return "headphones" }
            return "hifispeaker.fill"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeUSB:
            return "cable.connector"
        case kAudioDeviceTransportTypeBuiltIn:
            return lower.contains("headphone") ? "headphones" : "laptopcomputer"
        default:
            return "speaker.wave.2.fill"
        }
    }
}

@MainActor
final class AudioOutputSwitcher: ObservableObject {
    @Published private(set) var devices: [AudioOutputDevice] = []
    @Published private(set) var defaultDeviceID: AudioDeviceID?
    @Published private(set) var systemOutputDeviceID: AudioDeviceID?
    @Published private(set) var isMonitoring = false

    private let deviceProvider: () -> ([AudioOutputDevice], AudioDeviceID?)
    private let defaultSetter: (AudioDeviceID) -> Bool
    private let systemOutputDeviceProvider: () -> AudioDeviceID?
    private let installCoreAudioListeners: Bool

    nonisolated(unsafe) private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    nonisolated(unsafe) private var defaultListenerBlock: AudioObjectPropertyListenerBlock?

    private nonisolated static var devicesAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private nonisolated static var defaultOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private nonisolated static var systemOutputAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    init(
        deviceProvider: (() -> ([AudioOutputDevice], AudioDeviceID?))? = nil,
        defaultSetter: ((AudioDeviceID) -> Bool)? = nil,
        systemOutputDeviceProvider: (() -> AudioDeviceID?)? = nil
    ) {
        self.installCoreAudioListeners = (deviceProvider == nil)
        self.deviceProvider = deviceProvider ?? AudioOutputSwitcher.querySystemDevices
        self.defaultSetter = defaultSetter ?? AudioOutputSwitcher.setSystemDefaultOutputDevice
        if let systemOutputDeviceProvider {
            self.systemOutputDeviceProvider = systemOutputDeviceProvider
        } else if deviceProvider == nil {
            self.systemOutputDeviceProvider = AudioOutputSwitcher.querySystemOutputDeviceID
        } else {
            self.systemOutputDeviceProvider = { nil }
        }
    }

    deinit {
        if let block = devicesListenerBlock {
            var addr = Self.devicesAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        }
        if let block = defaultListenerBlock {
            var addr = Self.defaultOutputAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
        }
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard enabled != isMonitoring else { return }
        isMonitoring = enabled
        if enabled {
            if installCoreAudioListeners {
                startListeners()
            }
            refresh()
        } else {
            stopListeners()
        }
    }

    func refresh() {
        let (list, currentDefault) = deviceProvider()
        systemOutputDeviceID = systemOutputDeviceProvider()
        defaultDeviceID = currentDefault
        devices = list
    }

    /// Resolves the device targeted by "System Default": prefers built-in speakers,
    /// then any non-headphone built-in output (for localized speaker names), then any
    /// built-in output (e.g. wired headphones), then macOS's system alert output device,
    /// and finally the currently active output device.
    var recommendedDefaultDevice: AudioOutputDevice? {
        let builtIns = devices.filter(\.isBuiltIn)
        if let builtInSpeaker = builtIns.first(where: {
            $0.name.localizedCaseInsensitiveContains("speaker")
        }) {
            return builtInSpeaker
        }
        if let builtInPrimary = builtIns.first(where: {
            !$0.name.localizedCaseInsensitiveContains("headphone")
        }) {
            return builtInPrimary
        }
        if let anyBuiltIn = builtIns.first {
            return anyBuiltIn
        }
        if let sysID = systemOutputDeviceID,
           let sysDevice = devices.first(where: { $0.id == sysID }) {
            return sysDevice
        }
        return devices.first(where: \.isDefault) ?? devices.first
    }

    var isUsingRecommendedDefault: Bool {
        guard let target = recommendedDefaultDevice else { return false }
        return target.id == defaultDeviceID
    }

    var recommendedDefaultDetail: String {
        guard let target = recommendedDefaultDevice else {
            return "Follows macOS default output"
        }
        if target.isBuiltIn {
            return target.isDefault
                ? "Using built-in · \(target.name)"
                : "Switch to built-in · \(target.name)"
        }
        if let sysID = systemOutputDeviceID, sysID == target.id {
            return target.isDefault
                ? "Using macOS system · \(target.name)"
                : "Switch to macOS system · \(target.name)"
        }
        return target.isDefault
            ? "Using current · \(target.name)"
            : "Switch to \(target.name)"
    }

    @discardableResult
    func selectDefault() -> Bool {
        if installCoreAudioListeners {
            refresh()
        }
        guard let target = recommendedDefaultDevice else { return false }
        if target.id == defaultDeviceID {
            return true
        }
        return select(target)
    }

    @discardableResult
    func select(_ device: AudioOutputDevice) -> Bool {
        guard defaultSetter(device.id) else { return false }
        defaultDeviceID = device.id
        devices = devices.map { item in
            AudioOutputDevice(
                id: item.id,
                uid: item.uid,
                name: item.name,
                transportType: item.transportType,
                isDefault: item.id == device.id
            )
        }
        if installCoreAudioListeners {
            refresh()
        }
        return true
    }

    private func startListeners() {
        guard devicesListenerBlock == nil, defaultListenerBlock == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        var devAddr = Self.devicesAddress
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devAddr, .main, block) == noErr {
            devicesListenerBlock = block
        }
        var defAddr = Self.defaultOutputAddress
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defAddr, .main, block) == noErr {
            defaultListenerBlock = block
        }
    }

    private func stopListeners() {
        if let block = devicesListenerBlock {
            var addr = Self.devicesAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
            devicesListenerBlock = nil
        }
        if let block = defaultListenerBlock {
            var addr = Self.defaultOutputAddress
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, block)
            defaultListenerBlock = nil
        }
    }

    private static func querySystemDevices() -> ([AudioOutputDevice], AudioDeviceID?) {
        let system = AudioObjectID(kAudioObjectSystemObject)

        var defaultID: AudioDeviceID = 0
        var defaultSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var defAddr = defaultOutputAddress
        let hasDefault = AudioObjectGetPropertyData(system, &defAddr, 0, nil, &defaultSize, &defaultID) == noErr && defaultID != 0
        let resolvedDefault: AudioDeviceID? = hasDefault ? defaultID : nil

        var devAddr = devicesAddress
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &devAddr, 0, nil, &size) == noErr, size > 0 else {
            return ([], resolvedDefault)
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &devAddr, 0, nil, &size, &ids) == noErr else {
            return ([], resolvedDefault)
        }

        var result: [AudioOutputDevice] = []
        for id in ids {
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize) == noErr, streamSize > 0 else {
                continue
            }

            var transport: UInt32 = 0
            var transportSize = UInt32(MemoryLayout<UInt32>.size)
            var transportAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(id, &transportAddr, 0, nil, &transportSize, &transport)

            guard let uid = readString(id, selector: kAudioDevicePropertyDeviceUID),
                  let name = readString(id, selector: kAudioObjectPropertyName),
                  !name.isEmpty else {
                continue
            }

            result.append(AudioOutputDevice(
                id: id,
                uid: uid,
                name: name,
                transportType: transport,
                isDefault: id == resolvedDefault
            ))
        }

        result.sort { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return (result, resolvedDefault)
    }

    private static func readString(_ id: AudioObjectID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue: value))
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func querySystemOutputDeviceID() -> AudioDeviceID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var sysID: AudioDeviceID = 0
        var sysSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = systemOutputAddress
        let ok = AudioObjectGetPropertyData(system, &addr, 0, nil, &sysSize, &sysID) == noErr && sysID != 0
        return ok ? sysID : nil
    }

    private static func setSystemDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var mutableID = deviceID
        var addr = defaultOutputAddress
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &mutableID
        )
        return status == noErr
    }
}
