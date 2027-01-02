import AppKit
import EventKit
import Foundation

/// Read-only snapshot of an Apple Reminder suitable for notch display and quick capture.
struct ReminderItem: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var dueDate: Date?
    var listTitle: String
    var isCompleted: Bool
    var priority: Int

    init(
        id: String,
        title: String,
        dueDate: Date? = nil,
        listTitle: String = "",
        isCompleted: Bool = false,
        priority: Int = 0
    ) {
        self.id = id
        self.title = title
        self.dueDate = dueDate
        self.listTitle = listTitle
        self.isCompleted = isCompleted
        self.priority = priority
    }

    func dueLabel(now: Date, calendar: Calendar = .current) -> String? {
        guard let dueDate else { return nil }
        let dueDay = calendar.startOfDay(for: dueDate)
        let today = calendar.startOfDay(for: now)

        if dueDay < today {
            return isCompleted ? Self.shortDateFormatter(calendar: calendar).string(from: dueDate) : "Overdue"
        }
        if dueDay == today {
            return "Today"
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
           dueDay == tomorrow {
            return "Tomorrow"
        }
        return Self.shortDateFormatter(calendar: calendar).string(from: dueDate)
    }

    private static func shortDateFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM d"
        return formatter
    }
}

enum RemindersAccessState: String, Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

/// Opt-in Apple Reminders quick capture and due list backed by `EventKit`.
/// Never prompts on init and performs `0%` polling when disabled or unauthorized.
@MainActor
final class RemindersController: ObservableObject {
    nonisolated static let enabledDefaultsKey = "reminders.enabled"
    nonisolated static let maxDisplayedItems = 15
    nonisolated static let maxTitleChars = 200
    nonisolated static let lookaheadDays = 7

    @Published private(set) var accessState: RemindersAccessState = .notDetermined
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var reminders: [ReminderItem] = []
    @Published private(set) var isRefreshing: Bool = false
    @Published private(set) var lastError: String?

    private let defaults: UserDefaults?
    private let now: () -> Date
    private let autoReadSystemStatus: Bool
    private var isRequestingAccess = false

    init(
        defaults: UserDefaults? = .standard,
        now: @escaping () -> Date = Date.init,
        autoReadSystemStatus: Bool = true
    ) {
        self.defaults = defaults
        self.now = now
        self.autoReadSystemStatus = autoReadSystemStatus
        self.isEnabled = defaults?.bool(forKey: Self.enabledDefaultsKey) ?? false

        if autoReadSystemStatus {
            self.accessState = Self.currentSystemAccessState()
            if isEnabled && accessState == .authorized {
                refresh()
            }
        }
    }

    // MARK: - Pure Helpers

    nonisolated static func sanitizedTitle(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxTitleChars))
    }

    nonisolated static func sortReminders(_ items: [ReminderItem]) -> [ReminderItem] {
        items.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted {
                return !lhs.isCompleted
            }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (lDate?, rDate?):
                if lDate != rDate { return lDate < rDate }
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                break
            }
            let titleOrder = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            if lhs.title != rhs.title {
                return lhs.title < rhs.title
            }
            return lhs.id < rhs.id
        }
    }

    // MARK: - Controls

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledDefaultsKey)

        guard enabled else {
            reminders = []
            lastError = nil
            isRefreshing = false
            return
        }

        lastError = nil
        guard autoReadSystemStatus else { return }

        accessState = Self.currentSystemAccessState()
        switch accessState {
        case .authorized:
            refresh()
        case .denied:
            reminders = []
            lastError = "Reminders access denied. Enable it in System Settings."
        case .notDetermined:
            requestAccessAndRefreshIfNeeded()
        }
    }

    func refresh() {
        guard isEnabled, autoReadSystemStatus else { return }

        let currentStatus = Self.currentSystemAccessState()
        accessState = currentStatus
        guard currentStatus == .authorized else {
            reminders = []
            isRefreshing = false
            if currentStatus == .denied {
                lastError = "Reminders access denied. Enable it in System Settings."
            }
            return
        }
        guard !isRefreshing else { return }

        isRefreshing = true
        let referenceNow = now()
        Task { @MainActor [weak self] in
            let fetched = await Task.detached(priority: .utility) {
                await Self.fetchIncompleteReminders(now: referenceNow)
            }.value
            guard let self else { return }
            self.isRefreshing = false
            guard self.isEnabled, self.accessState == .authorized else { return }
            self.reminders = fetched
            self.lastError = nil
        }
    }

    @discardableResult
    func addReminder(title: String, dueDate: Date? = nil) async -> Bool {
        guard let cleanTitle = Self.sanitizedTitle(title) else {
            lastError = "Reminder title cannot be empty."
            return false
        }
        guard isEnabled, autoReadSystemStatus else {
            return false
        }

        let currentStatus = Self.currentSystemAccessState()
        accessState = currentStatus
        guard currentStatus == .authorized else {
            lastError = "Reminders access required."
            return false
        }

        let errorMessage = await Task.detached(priority: .utility) {
            Self.createReminder(title: cleanTitle, dueDate: dueDate)
        }.value

        if let errorMessage {
            lastError = errorMessage
            return false
        }
        lastError = nil
        refresh()
        return true
    }

    func toggleComplete(id: String) async {
        guard !id.isEmpty, isEnabled, autoReadSystemStatus else { return }

        let currentStatus = Self.currentSystemAccessState()
        accessState = currentStatus
        guard currentStatus == .authorized else {
            lastError = "Reminders access required."
            return
        }

        let errorMessage = await Task.detached(priority: .utility) {
            Self.flipReminderCompletion(id: id)
        }.value

        if let errorMessage {
            lastError = errorMessage
            return
        }
        lastError = nil
        refresh()
    }

    func openRemindersSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - EventKit Helpers

    private func requestAccessAndRefreshIfNeeded() {
        guard !isRequestingAccess else { return }
        isRequestingAccess = true
        Task { @MainActor [weak self] in
            let result = await Self.requestFullAccess()
            guard let self else { return }
            self.isRequestingAccess = false
            let updatedStatus = Self.currentSystemAccessState()
            self.accessState = result.granted ? .authorized : (updatedStatus == .notDetermined ? .denied : updatedStatus)
            if self.isEnabled && self.accessState == .authorized {
                self.lastError = nil
                self.refresh()
            } else {
                self.reminders = []
                if self.isEnabled {
                    self.lastError = result.error ?? "Reminders access denied. Enable it in System Settings."
                }
            }
        }
    }

    nonisolated private static func currentSystemAccessState() -> RemindersAccessState {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted, .writeOnly:
            return .denied
        @unknown default:
            return .denied
        }
    }

    nonisolated private static func requestFullAccess() async -> (granted: Bool, error: String?) {
        let store = EKEventStore()
        do {
            let granted = try await store.requestFullAccessToReminders()
            return (granted, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    nonisolated private static func fetchIncompleteReminders(now: Date) async -> [ReminderItem] {
        let store = EKEventStore()
        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil,
            ending: nil,
            calendars: nil
        )
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: lookaheadDays, to: now)
            ?? now.addingTimeInterval(Double(lookaheadDays) * 86_400)

        let items: [ReminderItem] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { rawReminders in
                let mapped: [ReminderItem] = (rawReminders ?? []).compactMap { reminder in
                    let dueDate = reminder.dueDateComponents.flatMap { calendar.date(from: $0) }
                    if let dueDate, dueDate > cutoff {
                        return nil
                    }
                    let title = (reminder.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { return nil }
                    return ReminderItem(
                        id: reminder.calendarItemIdentifier,
                        title: title,
                        dueDate: dueDate,
                        listTitle: reminder.calendar?.title ?? "",
                        isCompleted: reminder.isCompleted,
                        priority: reminder.priority
                    )
                }
                let sorted = sortReminders(mapped)
                continuation.resume(returning: Array(sorted.prefix(maxDisplayedItems)))
            }
        }
        _ = store
        return items
    }

    nonisolated private static func createReminder(title: String, dueDate: Date?) -> String? {
        let store = EKEventStore()
        guard let calendar = store.defaultCalendarForNewReminders() else {
            return "No default Reminders list found."
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        if let dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: dueDate)
        }
        do {
            try store.save(reminder, commit: true)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    nonisolated private static func flipReminderCompletion(id: String) -> String? {
        let store = EKEventStore()
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder else {
            return "Reminder not found."
        }
        item.isCompleted.toggle()
        do {
            try store.save(item, commit: true)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
