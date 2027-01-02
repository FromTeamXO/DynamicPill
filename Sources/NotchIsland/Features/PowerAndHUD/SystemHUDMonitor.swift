import AppKit
import ApplicationServices
import AudioToolbox
import Combine
import CoreAudio
import CoreGraphics
import Foundation

enum SystemHUDKind: Equatable {
    case volume(Float, muted: Bool)
    case brightness(Float)
}

@MainActor
final class SystemHUDMonitor: ObservableObject {
    enum MediaKeyAction: Equatable, Sendable {
        case volumeUp
        case volumeDown
        case mute
        case brightnessUp
        case brightnessDown
    }

    nonisolated static let replaceNativeDefaultsKey = "systemHUD.replaceNative"
    private nonisolated static let nxSystemDefinedEventType: CGEventType = CGEventType(rawValue: 14) ?? .null
    private nonisolated static let nxSystemDefinedMask: CGEventMask = CGEventMask(1) << 14

    @Published private(set) var volume: Float = 0.5
    @Published private(set) var isMuted: Bool = false
    @Published private(set) var brightness: Float = 0.5
    @Published private(set) var activeHUD: SystemHUDKind?
    @Published private(set) var capsLockActive: Bool = false
    @Published private(set) var capsLockEvent: Bool?
    @Published private(set) var replaceNativeHUD: Bool
    @Published private(set) var mediaKeyTapActive: Bool = false

    var capsLockHUDEnabled: Bool = true

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let observeSystem: Bool
    private let displayServicesHandle: UnsafeMutableRawPointer?
    private let getBrightnessFn: GetBrightnessFn?
    private let setBrightnessFn: SetBrightnessFn?

    nonisolated(unsafe) private var currentOutputDevice: AudioDeviceID = 0
    nonisolated(unsafe) private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    nonisolated(unsafe) private var devicePropertyListenerBlock: AudioObjectPropertyListenerBlock?
    nonisolated(unsafe) private var brightnessPollTimer: Timer?
    nonisolated(unsafe) private var mediaKeyTap: CFMachPort?
    nonisolated(unsafe) private var mediaKeyTapSource: CFRunLoopSource?
    nonisolated(unsafe) private var activeObserver: (any NSObjectProtocol)?
    private var swallowedKeys = Set<MediaKeyAction>()
    private var lastDirectHUDTime: TimeInterval = -Double.infinity
    private var powerLifecycle: SystemPowerLifecycle?
    private var dismissWorkItem: DispatchWorkItem?
    private var capsLockDismissWorkItem: DispatchWorkItem?
    nonisolated(unsafe) private var monitors: [Any] = []
    private var keyTime = -Double.infinity
    private var hasPrimedBrightness = false
    private var hasPrimedVolume = false
    private var monitoringEnabled = true
    private var targetDisplayID: CGDirectDisplayID = CGMainDisplayID()

    init(observeSystem: Bool = true) {
        self.observeSystem = observeSystem
        if observeSystem {
            let defaults = UserDefaults.standard
            if defaults.object(forKey: Self.replaceNativeDefaultsKey) != nil {
                self.replaceNativeHUD = defaults.bool(forKey: Self.replaceNativeDefaultsKey)
            } else {
                self.replaceNativeHUD = true
            }
            let dsHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
            self.displayServicesHandle = dsHandle
            if let dsHandle {
                self.getBrightnessFn = unsafeBitCast(dlsym(dsHandle, "DisplayServicesGetBrightness"), to: GetBrightnessFn?.self)
                self.setBrightnessFn = unsafeBitCast(dlsym(dsHandle, "DisplayServicesSetBrightness"), to: SetBrightnessFn?.self)
            } else {
                self.getBrightnessFn = nil
                self.setBrightnessFn = nil
            }
        } else {
            self.replaceNativeHUD = true
            self.displayServicesHandle = nil
            self.getBrightnessFn = nil
            self.setBrightnessFn = nil
            self.monitoringEnabled = false
            return
        }

        capsLockActive = NSEvent.modifierFlags.contains(.capsLock)
        setupAudioListeners()
        installEventMonitors()
        setupBrightnessPolling()
        installMediaKeyTapIfEligible()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.observeSystem,
                      self.monitoringEnabled,
                      self.replaceNativeHUD,
                      !self.mediaKeyTapActive else {
                    return
                }
                self.refreshMediaKeyTapStatus()
            }
        }
        powerLifecycle = SystemPowerLifecycle { [weak self] suspended in
            guard let self else { return }
            if suspended {
                stopBrightnessPolling()
                removeMediaKeyTap()
            } else if monitoringEnabled {
                refreshDefaultDevice(emitHUD: false)
                checkBrightness()
                startBrightnessPolling()
                installMediaKeyTapIfEligible()
            }
        }
    }

    deinit {
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        brightnessPollTimer?.invalidate()
        for token in monitors { NSEvent.removeMonitor(token) }
        Self.tearDownTap(tap: mediaKeyTap, source: mediaKeyTapSource)
        if let block = defaultDeviceListenerBlock {
            Self.removeDefaultDeviceListener(block: block)
        }
        if currentOutputDevice != 0, let block = devicePropertyListenerBlock {
            Self.removeDevicePropertyListeners(deviceID: currentOutputDevice, block: block)
        }
    }

    /// Parses an `NX_SYSDEFINED` (`subtype == 8`) media key event payload into one of the
    /// 5 volume/brightness actions intercepted for native HUD replacement.
    /// Returns `nil` for all other keys so playback/keyboard-backlight keys pass straight through.
    nonisolated static func parseSystemDefinedKey(
        subtype: Int16,
        data1: Int
    ) -> (action: MediaKeyAction, isKeyDown: Bool)? {
        guard subtype == 8 else { return nil }
        let keyCode = (data1 >> 16) & 0xFFFF
        let keyState = (data1 >> 8) & 0xFF
        let isKeyDown: Bool
        switch keyState {
        case 0x0A: isKeyDown = true
        case 0x0B: isKeyDown = false
        default: return nil
        }

        let action: MediaKeyAction
        switch keyCode {
        case 0: action = .volumeUp
        case 1: action = .volumeDown
        case 7: action = .mute
        case 2: action = .brightnessUp
        case 3: action = .brightnessDown
        default: return nil
        }
        return (action, isKeyDown)
    }

    /// Standard macOS step is 1/16; Option+Shift selects fine 1/64 adjustments.
    nonisolated static func stepDelta(for flags: CGEventFlags) -> Float {
        if flags.contains(.maskAlternate) && flags.contains(.maskShift) {
            return 1.0 / 64.0
        }
        return 1.0 / 16.0
    }

    /// Clamps `current + delta` to `[0, 1]` and snaps tiny boundary drift cleanly.
    nonisolated static func steppedLevel(current: Float, delta: Float) -> Float {
        let raw = current + delta
        guard raw.isFinite else { return min(max(current, 0), 1) }
        if raw <= 0.0005 { return 0 }
        if raw >= 0.9995 { return 1 }
        return min(max(raw, 0), 1)
    }

    func setReplaceNativeHUD(_ enabled: Bool) {
        replaceNativeHUD = enabled
        if observeSystem {
            UserDefaults.standard.set(enabled, forKey: Self.replaceNativeDefaultsKey)
        }
        if enabled {
            installMediaKeyTapIfEligible()
        } else {
            removeMediaKeyTap()
        }
    }

    func refreshMediaKeyTapStatus() {
        guard observeSystem else { return }
        if replaceNativeHUD && monitoringEnabled && powerLifecycle?.isSuspended != true {
            installMediaKeyTapIfEligible()
        } else {
            removeMediaKeyTap()
        }
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard observeSystem, enabled != monitoringEnabled else { return }
        monitoringEnabled = enabled
        if enabled {
            capsLockActive = NSEvent.modifierFlags.contains(.capsLock)
            setupAudioListeners()
            installEventMonitors()
            if powerLifecycle?.isSuspended != true {
                setupBrightnessPolling()
                installMediaKeyTapIfEligible()
            }
        } else {
            stopBrightnessPolling()
            removeMediaKeyTap()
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

    private func installMediaKeyTapIfEligible() {
        guard observeSystem,
              monitoringEnabled,
              replaceNativeHUD,
              powerLifecycle?.isSuspended != true,
              AXIsProcessTrusted() else {
            removeMediaKeyTap()
            return
        }
        if let tap = mediaKeyTap {
            CGEvent.tapEnable(tap: tap, enable: true)
            mediaKeyTapActive = true
            return
        }

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<SystemHUDMonitor>.fromOpaque(userInfo).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated {
                    if let tap = monitor.mediaKeyTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                }
                return Unmanaged.passUnretained(event)
            }
            guard type == SystemHUDMonitor.nxSystemDefinedEventType else {
                return Unmanaged.passUnretained(event)
            }
            guard let nsEvent = NSEvent(cgEvent: event),
                  let parsed = SystemHUDMonitor.parseSystemDefinedKey(
                      subtype: nsEvent.subtype.rawValue,
                      data1: nsEvent.data1
                  ) else {
                return Unmanaged.passUnretained(event)
            }
            let flags = event.flags
            let shouldSwallow = MainActor.assumeIsolated {
                monitor.handleInterceptedMediaKey(parsed.action, isKeyDown: parsed.isKeyDown, flags: flags)
            }
            return shouldSwallow ? nil : Unmanaged.passUnretained(event)
        }

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.nxSystemDefinedMask,
            callback: callback,
            userInfo: userInfo
        ) else {
            mediaKeyTapActive = false
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        mediaKeyTap = tap
        mediaKeyTapSource = source
        mediaKeyTapActive = true
    }

    private func removeMediaKeyTap() {
        let tap = mediaKeyTap
        let source = mediaKeyTapSource
        mediaKeyTap = nil
        mediaKeyTapSource = nil
        swallowedKeys.removeAll()
        if mediaKeyTapActive {
            mediaKeyTapActive = false
        }
        Self.tearDownTap(tap: tap, source: source)
    }

    private nonisolated static func tearDownTap(tap: CFMachPort?, source: CFRunLoopSource?) {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }
    }

    private func handleInterceptedMediaKey(_ action: MediaKeyAction, isKeyDown: Bool, flags: CGEventFlags) -> Bool {
        guard isKeyDown else {
            return swallowedKeys.remove(action) != nil
        }

        let step = Self.stepDelta(for: flags)
        let handled: Bool
        switch action {
        case .volumeUp:
            handled = applyVolumeAdjustment(by: step)
        case .volumeDown:
            handled = applyVolumeAdjustment(by: -step)
        case .mute:
            handled = toggleMute()
        case .brightnessUp:
            handled = applyBrightnessAdjustment(by: step)
        case .brightnessDown:
            handled = applyBrightnessAdjustment(by: -step)
        }
        if handled {
            swallowedKeys.insert(action)
        }
        return handled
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
        _ = applyVolumeAdjustment(by: delta)
    }

    @discardableResult
    private func applyVolumeAdjustment(by delta: Float) -> Bool {
        guard currentOutputDevice != 0 else { return false }
        let next = Self.steppedLevel(current: volume, delta: delta)
        var mutableVal = next
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(currentOutputDevice, &addr, &isSettable) == noErr,
              isSettable.boolValue else {
            return false
        }
        let status = AudioObjectSetPropertyData(
            currentOutputDevice,
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &mutableVal
        )
        guard status == noErr else { return false }
        volume = next
        if delta > 0 && isMuted {
            if writeMuteState(false) {
                isMuted = false
            }
        }
        lastDirectHUDTime = ProcessInfo.processInfo.systemUptime
        showHUD(.volume(next, muted: isMuted || next <= 0.001))
        return true
    }

    @discardableResult
    private func toggleMute() -> Bool {
        guard currentOutputDevice != 0 else { return false }
        let nextMuted = !isMuted
        guard writeMuteState(nextMuted) else { return false }
        isMuted = nextMuted
        lastDirectHUDTime = ProcessInfo.processInfo.systemUptime
        showHUD(.volume(volume, muted: nextMuted))
        return true
    }

    private func writeMuteState(_ muted: Bool) -> Bool {
        guard currentOutputDevice != 0 else { return false }
        var muteVal: UInt32 = muted ? 1 : 0
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var isSettable: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(currentOutputDevice, &muteAddr, &isSettable) == noErr,
              isSettable.boolValue else {
            return false
        }
        let status = AudioObjectSetPropertyData(
            currentOutputDevice,
            &muteAddr,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &muteVal
        )
        return status == noErr
    }

    private func applyBrightnessAdjustment(by delta: Float) -> Bool {
        guard let setBrightnessFn,
              let current = readBrightness(displayID: targetDisplayID) else {
            return false
        }
        let next = Self.steppedLevel(current: current, delta: delta)
        guard setBrightnessFn(targetDisplayID, next) == 0 else {
            return false
        }
        brightness = next
        lastDirectHUDTime = ProcessInfo.processInfo.systemUptime
        showHUD(.brightness(next))
        return true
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
        let justEmittedDirectly = ProcessInfo.processInfo.systemUptime - lastDirectHUDTime < 0.15
        if emitHUD && changed && !justEmittedDirectly {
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
            let justEmittedDirectly = ProcessInfo.processInfo.systemUptime - lastDirectHUDTime < 0.15
            if !justEmittedDirectly && ProcessInfo.processInfo.systemUptime - keyTime < 0.65 {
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
