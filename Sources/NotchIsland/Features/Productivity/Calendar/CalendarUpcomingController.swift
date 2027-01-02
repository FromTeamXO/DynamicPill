import AppKit
import EventKit
import Foundation

/// Read-only snapshot of an upcoming calendar event suitable for notch display and 1-tap join.
struct UpcomingCalendarEvent: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var startDate: Date
    var endDate: Date
    var isAllDay: Bool
    var calendarTitle: String
    var meetingURL: URL?
    var meetingProvider: String?

    init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarTitle: String = "",
        meetingURL: URL? = nil,
        meetingProvider: String? = nil
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarTitle = calendarTitle
        self.meetingURL = meetingURL
        self.meetingProvider = meetingProvider
    }

    func relativeLabel(now: Date) -> String {
        if endDate <= now {
            return "Ended"
        }
        if startDate <= now {
            return "Now"
        }
        let seconds = startDate.timeIntervalSince(now)
        let minutes = Int(ceil(seconds / 60.0))
        if minutes < 1 {
            return "Now"
        }
        if minutes < 60 {
            return "in \(minutes)m"
        }

        let calendar = Calendar.current
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(startDate, inSameDayAs: tomorrow) {
            return "Tomorrow"
        }

        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        return remainingMinutes == 0 ? "in \(hours)h" : "in \(hours)h \(remainingMinutes)m"
    }
}

enum CalendarAccessState: String, Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
}

/// Opt-in, read-only EventKit controller for the next upcoming meeting and strict allowlisted
/// 1-tap meeting links. Never prompts on init and consumes `0%` CPU when disabled or unauthorized.
@MainActor
final class CalendarUpcomingController: ObservableObject {
    nonisolated static let enabledDefaultsKey = "calendar.enabled"
    nonisolated static let maxUpcomingEvents = 5
    nonisolated static let lookaheadSeconds: TimeInterval = 24 * 60 * 60
    nonisolated static let refreshIntervalSeconds: TimeInterval = 60

    @Published private(set) var accessState: CalendarAccessState = .notDetermined
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var upcomingEvents: [UpcomingCalendarEvent] = []
    @Published private(set) var lastError: String?

    var nextEvent: UpcomingCalendarEvent? { upcomingEvents.first }

    private let defaults: UserDefaults?
    private let now: () -> Date
    private let autoReadSystemStatus: Bool
    private var isRequestingAccess = false
    private var isRefreshing = false
    nonisolated(unsafe) private var refreshTask: Task<Void, Never>?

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
                startRefreshLoop()
            }
        }
    }

    deinit {
        refreshTask?.cancel()
        refreshTask = nil
    }

    // MARK: - Strict Meeting Link Allowlist

    /// Extracts the first strictly allowlisted meeting URL from candidate strings (URL, location, notes).
    /// Rejects non-HTTPS web schemes, userinfo spoofing, arbitrary hosts, `javascript:`, and `file:`.
    nonisolated static func extractMeetingLink(from candidates: [String?]) -> (url: URL, provider: String)? {
        let pattern = #"(?i)\b(?:https|facetime|facetime-audio)://[^\s<>"'\[\]{}|\\^`]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let trailingPunctuation = CharacterSet(charactersIn: ").,;>]}!?'\"")
        for candidate in candidates {
            guard let text = candidate, !text.isEmpty else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex.matches(in: text, range: range)
            for match in matches {
                guard let swiftRange = Range(match.range, in: text) else { continue }
                let trimmed = String(text[swiftRange]).trimmingCharacters(in: trailingPunctuation)
                if let validated = validateMeetingURL(trimmed) {
                    return validated
                }
            }
        }
        return nil
    }

    nonisolated private static func validateMeetingURL(_ raw: String) -> (url: URL, provider: String)? {
        guard !raw.isEmpty,
              let components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              let url = components.url else {
            return nil
        }

        if scheme == "facetime" || scheme == "facetime-audio" {
            let target = (components.user.map { "\($0)@" } ?? "") + (components.host ?? "") + components.path
            guard components.password == nil,
                  !target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return (url, "FaceTime")
        }

        guard scheme == "https",
              components.user == nil,
              components.password == nil,
              let rawHost = components.host?.lowercased(),
              !rawHost.isEmpty,
              !rawHost.hasSuffix(".") else {
            return nil
        }

        if rawHost == "zoom.us" || rawHost.hasSuffix(".zoom.us") {
            return (url, "Zoom")
        }
        if rawHost == "meet.google.com" {
            return (url, "Google Meet")
        }
        if rawHost == "teams.microsoft.com" || rawHost == "teams.live.com" {
            return (url, "Teams")
        }
        if rawHost == "webex.com" || rawHost.hasSuffix(".webex.com") {
            return (url, "Webex")
        }
        return nil
    }

    // MARK: - Controls

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults?.set(enabled, forKey: Self.enabledDefaultsKey)

        guard enabled else {
            stopRefreshLoop()
            upcomingEvents = []
            lastError = nil
            return
        }

        lastError = nil
        guard autoReadSystemStatus else { return }

        accessState = Self.currentSystemAccessState()
        switch accessState {
        case .authorized:
            refresh()
            startRefreshLoop()
        case .denied:
            stopRefreshLoop()
            upcomingEvents = []
            lastError = "Calendar access denied. Enable it in System Settings."
        case .notDetermined:
            requestAccessAndRefreshIfNeeded()
        }
    }

    func refresh() {
        guard isEnabled, autoReadSystemStatus else { return }

        let currentStatus = Self.currentSystemAccessState()
        accessState = currentStatus
        guard currentStatus == .authorized else {
            stopRefreshLoop()
            upcomingEvents = []
            if currentStatus == .denied {
                lastError = "Calendar access denied. Enable it in System Settings."
            }
            return
        }
        guard !isRefreshing else { return }

        isRefreshing = true
        let referenceNow = now()
        Task { @MainActor [weak self] in
            let fetched = await Task.detached(priority: .utility) {
                Self.fetchUpcomingEvents(now: referenceNow)
            }.value
            guard let self else { return }
            self.isRefreshing = false
            guard self.isEnabled, self.accessState == .authorized else { return }
            self.upcomingEvents = fetched
            self.lastError = nil
        }
    }

    func join(_ event: UpcomingCalendarEvent) {
        guard let urlString = event.meetingURL?.absoluteString,
              let validated = Self.extractMeetingLink(from: [urlString]) else {
            return
        }
        NSWorkspace.shared.open(validated.url)
    }

    func openCalendarSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") else {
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
                self.startRefreshLoop()
            } else {
                self.stopRefreshLoop()
                self.upcomingEvents = []
                if self.isEnabled {
                    self.lastError = result.error ?? "Calendar access denied. Enable it in System Settings."
                }
            }
        }
    }

    private func startRefreshLoop() {
        guard refreshTask == nil, isEnabled, accessState == .authorized, autoReadSystemStatus else {
            return
        }
        refreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(Self.refreshIntervalSeconds))
                } catch {
                    break
                }
                guard !Task.isCancelled, let self else { break }
                guard self.isEnabled, self.accessState == .authorized else { break }
                self.refresh()
            }
        }
    }

    private func stopRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    nonisolated private static func currentSystemAccessState() -> CalendarAccessState {
        switch EKEventStore.authorizationStatus(for: .event) {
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
            let granted = try await store.requestFullAccessToEvents()
            return (granted, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    nonisolated private static func fetchUpcomingEvents(now: Date) -> [UpcomingCalendarEvent] {
        let store = EKEventStore()
        let end = now.addingTimeInterval(lookaheadSeconds)
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let rawEvents = store.events(matching: predicate)

        let filtered = rawEvents
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate {
                    return lhs.startDate < rhs.startDate
                }
                return (lhs.title ?? "") < (rhs.title ?? "")
            }

        var results: [UpcomingCalendarEvent] = []
        results.reserveCapacity(min(filtered.count, maxUpcomingEvents))
        for event in filtered.prefix(maxUpcomingEvents) {
            let trimmedTitle = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmedTitle.isEmpty ? "Untitled Event" : trimmedTitle
            let identifier = event.eventIdentifier ?? "\(event.startDate.timeIntervalSince1970)-\(title)"
            let meeting = extractMeetingLink(from: [event.url?.absoluteString, event.location, event.notes])
            results.append(UpcomingCalendarEvent(
                id: identifier,
                title: title,
                startDate: event.startDate,
                endDate: event.endDate,
                isAllDay: event.isAllDay,
                calendarTitle: event.calendar?.title ?? "",
                meetingURL: meeting?.url,
                meetingProvider: meeting?.provider
            ))
        }
        return results
    }
}
