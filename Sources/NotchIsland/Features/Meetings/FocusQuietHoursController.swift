import AppKit
import Foundation

struct QuietHoursSchedule: Equatable, Codable, Sendable {
    var isEnabled: Bool = false
    var startHour: Int = 22
    var startMinute: Int = 0
    var endHour: Int = 7
    var endMinute: Int = 0
    var allowCriticalOnly: Bool = true

    init(
        isEnabled: Bool = false,
        startHour: Int = 22,
        startMinute: Int = 0,
        endHour: Int = 7,
        endMinute: Int = 0,
        allowCriticalOnly: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.startHour = startHour
        self.startMinute = startMinute
        self.endHour = endHour
        self.endMinute = endMinute
        self.allowCriticalOnly = allowCriticalOnly
    }

    func clamped() -> QuietHoursSchedule {
        QuietHoursSchedule(
            isEnabled: isEnabled,
            startHour: min(23, max(0, startHour)),
            startMinute: min(59, max(0, startMinute)),
            endHour: min(23, max(0, endHour)),
            endMinute: min(59, max(0, endMinute)),
            allowCriticalOnly: allowCriticalOnly
        )
    }

    func isActive(at date: Date, calendar: Calendar = .current) -> Bool {
        let safe = clamped()
        guard safe.isEnabled else { return false }

        let startTotal = safe.startHour * 60 + safe.startMinute
        let endTotal = safe.endHour * 60 + safe.endMinute
        guard startTotal != endTotal else { return false }

        let components = calendar.dateComponents([.hour, .minute], from: date)
        let currentTotal = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        if startTotal < endTotal {
            // Same-day window, e.g. 13:00 -> 15:00
            return currentTotal >= startTotal && currentTotal < endTotal
        } else {
            // Overnight window, e.g. 22:00 -> 07:00
            return currentTotal >= startTotal || currentTotal < endTotal
        }
    }
}

enum AlertPriority: String, Sendable {
    case normal
    case critical
}

enum CallAppStatus: Equatable, Sendable {
    case idle
    case faceTimeRunning
    case callInProgressDisclosure
}

/// Focus-aware quiet-hours alert suppression and honest on-demand FaceTime presence check.
/// Uses only public macOS APIs with zero background polling and zero private telephony hooks.
@MainActor
final class FocusQuietHoursController: ObservableObject {
    nonisolated static let scheduleDefaultsKey = "focusQuietHours.schedule"
    nonisolated static let manualMuteDefaultsKey = "focusQuietHours.manualMute"

    @Published private(set) var schedule: QuietHoursSchedule
    @Published private(set) var manualQuietMode: Bool
    @Published private(set) var faceTimeRunning: Bool = false

    let callIslandNote = "Public macOS APIs cannot answer/decline FaceTime calls inside third-party apps; Dynamic Pill surfaces quick open/mute controls when FaceTime runs."

    private let defaults: UserDefaults?
    private let now: () -> Date
    private let calendar: Calendar

    init(
        defaults: UserDefaults? = .standard,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.defaults = defaults
        self.now = now
        self.calendar = calendar

        if let data = defaults?.data(forKey: Self.scheduleDefaultsKey),
           let decoded = try? JSONDecoder().decode(QuietHoursSchedule.self, from: data) {
            self.schedule = decoded.clamped()
        } else {
            self.schedule = QuietHoursSchedule()
        }

        self.manualQuietMode = defaults?.bool(forKey: Self.manualMuteDefaultsKey) ?? false
    }

    var callStatus: CallAppStatus {
        faceTimeRunning ? .faceTimeRunning : .idle
    }

    func setManualQuietMode(_ enabled: Bool) {
        manualQuietMode = enabled
        defaults?.set(enabled, forKey: Self.manualMuteDefaultsKey)
    }

    func updateSchedule(_ newSchedule: QuietHoursSchedule) {
        let clamped = newSchedule.clamped()
        schedule = clamped
        if let data = try? JSONEncoder().encode(clamped) {
            defaults?.set(data, forKey: Self.scheduleDefaultsKey)
        }
    }

    func shouldSuppressAlert(priority: AlertPriority = .normal, at date: Date? = nil) -> Bool {
        let targetDate = date ?? now()
        let quietActive = manualQuietMode || schedule.isActive(at: targetDate, calendar: calendar)
        guard quietActive else { return false }

        switch priority {
        case .normal:
            return true
        case .critical:
            return !schedule.allowCriticalOnly
        }
    }

    func refreshFaceTimePresence() {
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.FaceTime")
        faceTimeRunning = matches.contains { !$0.isTerminated }
    }

    func openFaceTime() {
        guard let url = URL(string: "facetime://") else { return }
        NSWorkspace.shared.open(url)
    }
}
