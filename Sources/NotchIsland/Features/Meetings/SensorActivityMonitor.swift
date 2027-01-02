import Combine
import CoreMediaIO
import Foundation

@MainActor
final class SensorActivityMonitor: ObservableObject {
    @Published private(set) var isCameraActive: Bool = false

    @Published private(set) var microphoneUser: String?
    var isMicrophoneActive: Bool { microphoneUser != nil }
    var hasActiveSensor: Bool { isCameraActive || isMicrophoneActive }

    nonisolated(unsafe) private var pollTimer: Timer?
    private var powerLifecycle: SystemPowerLifecycle?

    init() {
        checkSensors()
        startPolling()
        powerLifecycle = SystemPowerLifecycle { [weak self] suspended in
            guard let self else { return }
            if suspended {
                stopPolling()
            } else {
                checkSensors()
                startPolling()
            }
        }
    }

    deinit {
        pollTimer?.invalidate()
    }

    private func startPolling() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkSensors()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func checkSensors() {
        let input = MicrophoneActivity.currentUser()
        if input != microphoneUser { microphoneUser = input }

        var dataSize: UInt32 = 0
        var dataUsed: UInt32 = 0
        var camAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let sizeStatus = CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject),
            &camAddr,
            0,
            nil,
            &dataSize
        )
        guard sizeStatus == noErr, dataSize > 0 else {
            if isCameraActive { isCameraActive = false }
            return
        }

        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        let listStatus = CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject),
            &camAddr,
            0,
            nil,
            dataSize,
            &dataUsed,
            &devices
        )
        guard listStatus == noErr else {
            if isCameraActive { isCameraActive = false }
            return
        }

        var anyRunning = false
        var runAddr = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        let runSize = UInt32(MemoryLayout<UInt32>.size)

        for device in devices {
            var running: UInt32 = 0
            var runUsed: UInt32 = 0
            let status = CMIOObjectGetPropertyData(device, &runAddr, 0, nil, runSize, &runUsed, &running)
            if status == noErr, running != 0 {
                anyRunning = true
                break
            }
        }

        if isCameraActive != anyRunning {
            isCameraActive = anyRunning
        }
    }
}
