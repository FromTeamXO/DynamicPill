import AppKit
import Combine
import CoreAudio
import CoreMediaIO
import Foundation

@MainActor
final class MeetingSurvivalController: ObservableObject {
    @Published private(set) var isCameraActive = false
    @Published private(set) var isMicActive = false
    @Published private(set) var micUser: String?
    @Published private(set) var isMicMuted = false
    @Published private(set) var isMonitoring = false

    private var savedInputVolume: Float32?
    private var mutedByUs = false
    nonisolated(unsafe) private var pollTimer: Timer?

    deinit {
        pollTimer?.invalidate()
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard enabled != isMonitoring else { return }
        isMonitoring = enabled
        if enabled {
            pollSensors()
            startPolling()
        } else {
            stopPolling()
            isCameraActive = false
            isMicActive = false
            micUser = nil
        }
    }

    @discardableResult
    func toggleMicMute() -> Bool {
        guard let deviceID = defaultInputDeviceID() else { return false }
        let targetMute = !isMicMuted

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )

        var hasMute = AudioObjectHasProperty(deviceID, &muteAddr)
        var isSettable: DarwinBoolean = false
        if hasMute {
            _ = AudioObjectIsPropertySettable(deviceID, &muteAddr, &isSettable)
            hasMute = isSettable.boolValue
        }

        if hasMute {
            var value: UInt32 = targetMute ? 1 : 0
            let status = AudioObjectSetPropertyData(
                deviceID,
                &muteAddr,
                0,
                nil,
                UInt32(MemoryLayout<UInt32>.size),
                &value
            )
            if status == noErr {
                isMicMuted = targetMute
                mutedByUs = targetMute
                return true
            }
        }

        // Fallback: adjust scalar input volume and save prior value for safe restore.
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &volAddr) else { return false }

        if targetMute {
            var currentVol: Float32 = 1.0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(deviceID, &volAddr, 0, nil, &size, &currentVol) == noErr {
                savedInputVolume = currentVol
            }
            var zero: Float32 = 0.0
            let status = AudioObjectSetPropertyData(
                deviceID,
                &volAddr,
                0,
                nil,
                UInt32(MemoryLayout<Float32>.size),
                &zero
            )
            if status == noErr {
                isMicMuted = true
                mutedByUs = true
                return true
            }
        } else {
            var restore: Float32 = savedInputVolume ?? 1.0
            savedInputVolume = nil
            let status = AudioObjectSetPropertyData(
                deviceID,
                &volAddr,
                0,
                nil,
                UInt32(MemoryLayout<Float32>.size),
                &restore
            )
            if status == noErr {
                isMicMuted = false
                mutedByUs = false
                return true
            }
        }

        return false
    }

    func restoreMuteIfNeeded() {
        guard mutedByUs && isMicMuted else { return }
        _ = toggleMicMute()
    }

    var cameraStatusTooltip: String {
        if isCameraActive {
            return "Camera in use — click for Camera Privacy settings"
        }
        return "Camera off — click for Camera Privacy settings (macOS blocks hardware camera kill by third-party apps)"
    }

    func openCameraPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollSensors()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func pollSensors() {
        let user = MicrophoneActivity.currentUser()
        if user != micUser {
            micUser = user
            isMicActive = user != nil
        }

        let cameraRunning = Self.isAnyCameraRunning()
        if cameraRunning != isCameraActive {
            isCameraActive = cameraRunning
        }
    }

    private func defaultInputDeviceID() -> AudioDeviceID? {
        var deviceID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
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
        return (status == noErr && deviceID != 0) ? deviceID : nil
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
}
