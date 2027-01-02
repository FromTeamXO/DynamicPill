import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 4 — FocusQuietHoursController")
@MainActor
struct FocusQuietHoursControllerTests {
    @Test("Clamps schedule and evaluates overnight, same-day, and degenerate windows accurately")
    func scheduleEvaluation() {
        let clamped = QuietHoursSchedule(
            isEnabled: true,
            startHour: 29,
            startMinute: -5,
            endHour: -2,
            endMinute: 99,
            allowCriticalOnly: true
        ).clamped()
        #expect(clamped.startHour == 23)
        #expect(clamped.startMinute == 0)
        #expect(clamped.endHour == 0)
        #expect(clamped.endMinute == 59)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func at(_ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: hour, minute: minute))!
        }

        let overnight = QuietHoursSchedule(isEnabled: true, startHour: 22, startMinute: 0, endHour: 7, endMinute: 0)
        #expect(overnight.isActive(at: at(23, 30), calendar: calendar) == true)
        #expect(overnight.isActive(at: at(6, 59), calendar: calendar) == true)
        #expect(overnight.isActive(at: at(7, 0), calendar: calendar) == false)
        #expect(overnight.isActive(at: at(14, 0), calendar: calendar) == false)

        let sameDay = QuietHoursSchedule(isEnabled: true, startHour: 13, startMinute: 0, endHour: 15, endMinute: 0)
        #expect(sameDay.isActive(at: at(13, 0), calendar: calendar) == true)
        #expect(sameDay.isActive(at: at(14, 45), calendar: calendar) == true)
        #expect(sameDay.isActive(at: at(15, 0), calendar: calendar) == false)

        let degenerate = QuietHoursSchedule(isEnabled: true, startHour: 10, startMinute: 0, endHour: 10, endMinute: 0)
        #expect(degenerate.isActive(at: at(10, 0), calendar: calendar) == false)
    }

    @Test("shouldSuppressAlert honors manual mute, schedule, allowCriticalOnly, and persistence")
    func suppressionAndPersistence() {
        let (suiteName, defaults) = makeTestDefaults("quiet-hours")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let night = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 23, minute: 0))!
        let day = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12, minute: 0))!

        let controller = FocusQuietHoursController(defaults: defaults, now: { day }, calendar: calendar)
        #expect(controller.shouldSuppressAlert(priority: .normal) == false)

        controller.setManualQuietMode(true)
        #expect(controller.shouldSuppressAlert(priority: .normal, at: day) == true)
        #expect(controller.shouldSuppressAlert(priority: .critical, at: day) == false)

        controller.updateSchedule(QuietHoursSchedule(isEnabled: true, startHour: 22, startMinute: 0, endHour: 7, endMinute: 0, allowCriticalOnly: false))
        #expect(controller.shouldSuppressAlert(priority: .critical, at: day) == true)

        controller.setManualQuietMode(false)
        #expect(controller.shouldSuppressAlert(priority: .normal, at: day) == false)
        #expect(controller.shouldSuppressAlert(priority: .normal, at: night) == true)
        #expect(controller.shouldSuppressAlert(priority: .critical, at: night) == true)

        let reloaded = FocusQuietHoursController(defaults: defaults, now: { night }, calendar: calendar)
        #expect(reloaded.schedule.isEnabled == true)
        #expect(reloaded.schedule.allowCriticalOnly == false)
        #expect(reloaded.manualQuietMode == false)
    }
}
