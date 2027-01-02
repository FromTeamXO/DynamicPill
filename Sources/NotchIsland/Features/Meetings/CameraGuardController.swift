import AppKit
import Foundation

struct CameraGuardEvent: Identifiable, Equatable, Codable, Sendable {
    var id: UUID
    var timestamp: Date
    var isActive: Bool
    var note: String

    init(
        id: UUID = UUID(),
        timestamp: Date,
        isActive: Bool,
        note: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.isActive = isActive
        self.note = note
    }
}

/// Off-by-default camera activation detector and bounded alert log.
/// Designed to receive edge updates from `SensorActivityMonitor.isCameraActive`
/// (public CoreMediaIO `kCMIODevicePropertyDeviceIsRunningSomewhere`) with zero polling overhead.
@MainActor
final class CameraGuardController: ObservableObject {
    nonisolated static let enabledDefaultsKey = "cameraGuard.enabled"
    nonisolated static let maxEvents = 25

    @Published private(set) var isEnabled: Bool
    @Published private(set) var isCameraInUse: Bool = false
    @Published private(set) var events: [CameraGuardEvent] = []
    @Published private(set) var lastAlertAt: Date?

    /// Invoked only on state transitions while `isEnabled` is `true`.
    var onCameraStateChange: ((Bool) -> Void)?

    let capabilityNote = "Alerts via public macOS camera-use events. Blocking other apps requires OS privacy controls."

    private let defaults: UserDefaults?
    private let now: () -> Date

    init(defaults: UserDefaults? = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        self.isEnabled = defaults?.bool(forKey: Self.enabledDefaultsKey) ?? false
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledDefaultsKey)
        if !enabled {
            isCameraInUse = false
            lastAlertAt = nil
        }
    }

    /// Idempotent edge-detector: logs and notifies only when `isActive` differs from `isCameraInUse`.
    func ingestCameraState(isActive: Bool) {
        guard isEnabled else { return }
        guard isActive != isCameraInUse else { return }

        let timestamp = now()
        isCameraInUse = isActive

        let event = CameraGuardEvent(
            timestamp: timestamp,
            isActive: isActive,
            note: isActive ? "Camera activated" : "Camera turned off"
        )
        events.insert(event, at: 0)
        if events.count > Self.maxEvents {
            events.removeLast(events.count - Self.maxEvents)
        }

        if isActive {
            lastAlertAt = timestamp
        }
        onCameraStateChange?(isActive)
    }

    func clearLog() {
        events.removeAll()
        lastAlertAt = nil
    }

    func openCameraPrivacySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
