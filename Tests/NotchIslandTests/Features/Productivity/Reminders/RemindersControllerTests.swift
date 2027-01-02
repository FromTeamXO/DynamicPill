import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 3 — RemindersController")
@MainActor
struct RemindersControllerTests {
    @Test("sanitizedTitle trims, rejects blank input, and clamps to 200 characters")
    func sanitizedTitleBehavior() {
        #expect(RemindersController.sanitizedTitle("   \n\t  ") == nil)
        #expect(RemindersController.sanitizedTitle("  Buy milk  ") == "Buy milk")
        let longTitle = String(repeating: "R", count: 250)
        #expect(RemindersController.sanitizedTitle(longTitle)?.count == RemindersController.maxTitleChars)
    }

    @Test("sortReminders orders incomplete first, earliest due first, and undated last")
    func sortOrder() {
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        let undated = ReminderItem(id: "u", title: "Zeta", dueDate: nil, isCompleted: false)
        let later = ReminderItem(id: "l", title: "Later", dueDate: base.addingTimeInterval(3600), isCompleted: false)
        let earlier = ReminderItem(id: "e", title: "Earlier", dueDate: base, isCompleted: false)
        let completed = ReminderItem(id: "c", title: "Done", dueDate: base.addingTimeInterval(-3600), isCompleted: true)

        let sorted = RemindersController.sortReminders([completed, undated, later, earlier])
        #expect(sorted.map(\.id) == ["e", "l", "u", "c"])
    }

    @Test("dueLabel formats overdue, today, tomorrow, and short future dates")
    func dueLabels() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 12))!

        let overdue = ReminderItem(id: "1", title: "Old", dueDate: calendar.date(byAdding: .day, value: -1, to: now))
        let today = ReminderItem(id: "2", title: "Now", dueDate: calendar.startOfDay(for: now))
        let tomorrow = ReminderItem(id: "3", title: "Next", dueDate: calendar.date(byAdding: .day, value: 1, to: now))
        let future = ReminderItem(id: "4", title: "Later", dueDate: calendar.date(from: DateComponents(year: 2027, month: 1, day: 20)))
        let undated = ReminderItem(id: "5", title: "None", dueDate: nil)

        #expect(overdue.dueLabel(now: now, calendar: calendar) == "Overdue")
        #expect(today.dueLabel(now: now, calendar: calendar) == "Today")
        #expect(tomorrow.dueLabel(now: now, calendar: calendar) == "Tomorrow")
        #expect(future.dueLabel(now: now, calendar: calendar) == "Jan 20")
        #expect(undated.dueLabel(now: now, calendar: calendar) == nil)
    }

    @Test("Defaults disabled without touching EventKit when autoReadSystemStatus is false")
    func defaultsDisabled() {
        let (suiteName, defaults) = makeTestDefaults("reminders")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = RemindersController(defaults: defaults, autoReadSystemStatus: false)
        #expect(controller.isEnabled == false)
        #expect(controller.accessState == .notDetermined)
        #expect(controller.reminders.isEmpty)

        controller.setEnabled(true)
        #expect(controller.isEnabled == true)
        #expect(defaults.bool(forKey: RemindersController.enabledDefaultsKey) == true)

        controller.setEnabled(false)
        #expect(controller.isEnabled == false)
        #expect(controller.reminders.isEmpty)
    }
}
