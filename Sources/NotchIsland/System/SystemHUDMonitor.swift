import AudioToolbox
import Combine
import CoreAudio
import CoreGraphics
import Foundation
import AppKit

enum SystemHUDKind: Equatable {
    case volume(Float, muted: Bool)
    case brightness(Float)
}

@MainActor
final class SystemHUDMonitor: ObservableObject {
    @Published private(set) var volume: Float = 0.5
    @Published private(set) var isMuted: Bool = false
    @Published private(set) var brightness: Float = 0.5
    @Published private(set) var activeHUD: SystemHUDKind?
    @Published private(set) var capsLockActive: Bool = false
    @Published private(set) var capsLockEvent: Bool?

    var capsLockHUDEnabled: Bool = true

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32

    private let displayServicesHandle: UnsafeMutableRawPointer?
    private let getBrightnessFn: GetBrightnessFn?

    nonisolated(unsafe) private var currentOutputDevice: AudioDeviceID = 0
    nonisolated(unsafe) private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    nonisolated(unsafe) private var devicePropertyListenerBlock: AudioObjectPropertyListenerBlock?
    nonisolated(unsafe) private var brightnessPollTimer: Timer?
    private var powerLifecycle: SystemPowerLifecycle?
    private var dismissWorkItem: DispatchWorkItem?
    private var capsLockDismissWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var monitors: [Any] = []
    private var keyTime = -Double.infinity
    private var hasPrimedBrightness = false
    private var hasPrimedVolume = false
    private var monitoringEnabled = true
    private var targetDisplayID: CGDirectDisplayID = CGMainDisplayID()

    init() {
        let dsHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        self.displayServicesHandle = dsHandle
        if let dsHandle {
            self.getBrightnessFn = unsafeBitCast(dlsym(dsHandle, "DisplayServicesGetBrightness"), to: GetBrightnessFn?.self)
        } else {
            self.getBrightnessFn = nil
        }

        capsLockActive = NSEvent.modifierFlags.contains(.capsLock)
        setupAudioListeners()
        installEventMonitors()
        setupBrightnessPolling()
        powerLifecycle = SystemPowerLifecycle { [weak self] suspended in
            guard let self else { return }
            if suspended {
                stopBrightnessPolling()
            } else if monitoringEnabled {
                refreshDefaultDevice(emitHUD: false)
                checkBrightness()
                startBrightnessPolling()
            }
        }
    }

    deinit {
        brightnessPollTimer?.invalidate()
        for token in monitors { NSEvent.removeMonitor(token) }
        if let block = defaultDeviceListenerBlock {
            Self.removeDefaultDeviceListener(block: block)
        }
        if currentOutputDevice != 0, let block = devicePropertyListenerBlock {
            Self.removeDevicePropertyListeners(deviceID: currentOutputDevice, block: block)
        }
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard enabled != monitoringEnabled else { return }
        monitoringEnabled = enabled
        if enabled {
            capsLockActive = NSEvent.modifierFlags.contains(.capsLock)
            setupAudioListeners()
            installEventMonitors()
            if powerLifecycle?.isSuspended != true {
                setupBrightnessPolling()
            }
        } else {
            stopBrightnessPolling()
            removeEventMonitors()
            removeDeviceListeners()
            if let block = defaultDeviceListenerBlock {
                Self.removeDefaultDeviceListener(block: block)
                defaultDeviceListenerBlock = nil
            }
            dismissWorkItem?.cancel()
            dismissWorkItem = nil
            capsLockDismissWorkItem?.cancel()
            capsLockDismissWorkItem = nil
            activeHUD = nil
            capsLockEvent = nil
        }
    }

    private func installEventMonitors() {
        removeEventMonitors()
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.brightnessKey(event)
                }
            },
            NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.brightnessKey(event)
                }
                return event
            },
            NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handleFlagsChanged(event)
                }
            },
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handleFlagsChanged(event)
                }
                return event
            }
        ].compactMap { $0 }
    }

    private func removeEventMonitors() {
        for token in monitors {
            NSEvent.removeMonitor(token)
        }
        monitors.removeAll()
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let isOn = event.modifierFlags.contains(.capsLock)
        guard isOn != capsLockActive else { return }
        capsLockActive = isOn
        guard capsLockHUDEnabled else { return }
        capsLockEvent = isOn
        capsLockDismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.capsLockEvent = nil
        }
        capsLockDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func updateDisplayID(_ displayID: CGDirectDisplayID) {
        targetDisplayID = displayID
        if let val = readBrightness(displayID: displayID) {
            brightness = val
        }
    }

    func adjustVolume(by delta: Float) {
        guard currentOutputDevice != 0 else { return }
        let next = min(max(volume + delta, 0), 1)
        var mutableVal = next
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(
            currentOutputDevice,
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &mutableVal
        )
        if status == noErr {
            volume = next
            showHUD(.volume(next, muted: isMuted || next <= 0.001))
        }
    }

    private func setupAudioListeners() {
        refreshDefaultDevice(emitHUD: false)

        var defaultAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshDefaultDevice(emitHUD: false)
            }
        }
        defaultDeviceListenerBlock = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultAddr,
            DispatchQueue.main,
            block
        )
    }

    private func refreshDefaultDevice(emitHUD: Bool) {
        removeDeviceListeners()

        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != 0 else { return }
        currentOutputDevice = deviceID

        readAudioState(emitHUD: emitHUD)

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.readAudioState(emitHUD: true)
            }
        }
        devicePropertyListenerBlock = listener

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(deviceID, &volAddr, DispatchQueue.main, listener)

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, listener)
    }

    private nonisolated static func removeDefaultDeviceListener(block: @escaping AudioObjectPropertyListenerBlock) {
        var defaultAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultAddr,
            DispatchQueue.main,
            block
        )
    }

    private nonisolated static func removeDevicePropertyListeners(
        deviceID: AudioDeviceID,
        block: @escaping AudioObjectPropertyListenerBlock
    ) {
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(deviceID, &volAddr, DispatchQueue.main, block)

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(deviceID, &muteAddr, DispatchQueue.main, block)
    }

    private func removeDeviceListeners() {
        defer {
            devicePropertyListenerBlock = nil
            currentOutputDevice = 0
        }
        guard currentOutputDevice != 0, let block = devicePropertyListenerBlock else { return }
        Self.removeDevicePropertyListeners(deviceID: currentOutputDevice, block: block)
    }

    private func readAudioState(emitHUD: Bool) {
        guard currentOutputDevice != 0 else { return }
        var newVol: Float32 = volume
        var vSize = UInt32(MemoryLayout<Float32>.size)
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let volOK = AudioObjectGetPropertyData(currentOutputDevice, &volAddr, 0, nil, &vSize, &newVol) == noErr

        var muteVal: UInt32 = 0
        var mSize = UInt32(MemoryLayout<UInt32>.size)
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let muteOK = AudioObjectGetPropertyData(currentOutputDevice, &muteAddr, 0, nil, &mSize, &muteVal) == noErr

        let muted = muteOK ? (muteVal != 0) : false
        let clampedVol = volOK ? min(max(newVol, 0), 1) : volume
        let changed = abs(clampedVol - volume) > 0.005 || muted != isMuted

        volume = clampedVol
        isMuted = muted

        if !hasPrimedVolume {
            hasPrimedVolume = true
            return
        }
        if emitHUD && changed {
            showHUD(.volume(clampedVol, muted: muted))
        }
    }

    private func setupBrightnessPolling() {
        if let initial = readBrightness(displayID: targetDisplayID) {
            brightness = initial
        }
        hasPrimedBrightness = true
        startBrightnessPolling()
    }

    private func startBrightnessPolling() {
        guard brightnessPollTimer == nil else { return }
        brightnessPollTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkBrightness()
            }
        }
    }

    private func stopBrightnessPolling() {
        brightnessPollTimer?.invalidate()
        brightnessPollTimer = nil
    }

    private func readBrightness(displayID: CGDirectDisplayID) -> Float? {
        guard let getBrightnessFn else { return nil }
        var value: Float = -1
        let status = getBrightnessFn(displayID, &value)
        guard status == 0, value >= 0, value <= 1 else { return nil }
        return value
    }

    private func brightnessKey(_ event: NSEvent) {
        guard event.subtype.rawValue == 8, [2, 3].contains((event.data1 >> 16) & 0xffff),
              (event.data1 >> 8) & 0xff == 0x0a else { return }
        keyTime = ProcessInfo.processInfo.systemUptime
    }

    private func checkBrightness() {
        guard let current = readBrightness(displayID: targetDisplayID) else { return }
        if !hasPrimedBrightness {
            brightness = current
            hasPrimedBrightness = true
            return
        }
        if abs(current - brightness) > 0.008 {
            brightness = current
            if ProcessInfo.processInfo.systemUptime - keyTime < 0.65 {
                showHUD(.brightness(current))
                keyTime = -.infinity
            }
        }
    }

    private func showHUD(_ hud: SystemHUDKind) {
        activeHUD = hud
        dismissWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.activeHUD = nil
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }
}
