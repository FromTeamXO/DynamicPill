import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 2 — CalendarUpcomingController")
@MainActor
struct CalendarUpcomingControllerTests {
    @Test("extractMeetingLink allows trusted providers and rejects unsafe schemes or spoofs")
    func meetingLinkAllowlist() {
        let zoom = CalendarUpcomingController.extractMeetingLink(from: ["Join here: https://zoom.us/j/123456)."])
        #expect(zoom?.provider == "Zoom")
        #expect(zoom?.url.absoluteString == "https://zoom.us/j/123456")

        let regionalZoom = CalendarUpcomingController.extractMeetingLink(from: [nil, "https://us02web.zoom.us/j/999?pwd=abc"])
        #expect(regionalZoom?.provider == "Zoom")

        let meet = CalendarUpcomingController.extractMeetingLink(from: ["(https://meet.google.com/abc-defg-hij),"])
        #expect(meet?.provider == "Google Meet")
        #expect(meet?.url.absoluteString == "https://meet.google.com/abc-defg-hij")

        let teams = CalendarUpcomingController.extractMeetingLink(from: ["https://teams.microsoft.com/l/meetup-join/19%3ameeting_123"])
        #expect(teams?.provider == "Teams")

        let teamsLive = CalendarUpcomingController.extractMeetingLink(from: ["https://teams.live.com/meet/98765"])
        #expect(teamsLive?.provider == "Teams")

        let webex = CalendarUpcomingController.extractMeetingLink(from: ["https://acme.webex.com/meet/alex"])
        #expect(webex?.provider == "Webex")

        let facetimePhone = CalendarUpcomingController.extractMeetingLink(from: ["facetime://+15551234567"])
        #expect(facetimePhone?.provider == "FaceTime")

        let facetimeEmail = CalendarUpcomingController.extractMeetingLink(from: ["facetime-audio://alice@example.com"])
        #expect(facetimeEmail?.provider == "FaceTime")

        // Rejected schemes, hosts, userinfo spoofing, and redirect parameters.
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["http://zoom.us/j/123"]) == nil)
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["javascript:alert(1)"]) == nil)
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["file:///etc/passwd"]) == nil)
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["https://evilzoom.us/j/123"]) == nil)
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["https://example.com/meeting"]) == nil)
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["https://zoom.us@evil.com/j/123"]) == nil)
        #expect(CalendarUpcomingController.extractMeetingLink(from: ["https://evil.com?next=https://zoom.us/j/123"]) == nil)
    }

    @Test("relativeLabel formats ended, live, minutes, hours, and tomorrow cleanly")
    func relativeLabels() {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 10, hour: 10, minute: 0))!

        let ended = UpcomingCalendarEvent(
            id: "1",
            title: "Past",
            startDate: now.addingTimeInterval(-3600),
            endDate: now.addingTimeInterval(-60)
        )
        #expect(ended.relativeLabel(now: now) == "Ended")

        let live = UpcomingCalendarEvent(
            id: "2",
            title: "Standup",
            startDate: now.addingTimeInterval(-300),
            endDate: now.addingTimeInterval(900)
        )
        #expect(live.relativeLabel(now: now) == "Now")

        let inMinutes = UpcomingCalendarEvent(
            id: "3",
            title: "Sync",
            startDate: now.addingTimeInterval(8 * 60),
            endDate: now.addingTimeInterval(38 * 60)
        )
        #expect(inMinutes.relativeLabel(now: now) == "in 8m")

        let inHours = UpcomingCalendarEvent(
            id: "4",
            title: "Review",
            startDate: now.addingTimeInterval(72 * 60),
            endDate: now.addingTimeInterval(132 * 60)
        )
        #expect(inHours.relativeLabel(now: now) == "in 1h 12m")

        let tomorrow = calendar.date(from: DateComponents(year: 2027, month: 1, day: 11, hour: 9, minute: 0))!
        let nextDay = UpcomingCalendarEvent(
            id: "5",
            title: "Planning",
            startDate: tomorrow,
            endDate: tomorrow.addingTimeInterval(1800)
        )
        #expect(nextDay.relativeLabel(now: now) == "Tomorrow")
    }

    @Test("Defaults disabled without touching EventKit when autoReadSystemStatus is false")
    func defaultsDisabledWithoutPrompt() {
        let (suiteName, defaults) = makeTestDefaults("calendar")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = CalendarUpcomingController(defaults: defaults, autoReadSystemStatus: false)
        #expect(controller.isEnabled == false)
        #expect(controller.accessState == .notDetermined)
        #expect(controller.upcomingEvents.isEmpty)
        #expect(controller.nextEvent == nil)

        controller.setEnabled(true)
        #expect(controller.isEnabled == true)
        #expect(defaults.bool(forKey: CalendarUpcomingController.enabledDefaultsKey) == true)

        controller.setEnabled(false)
        #expect(controller.isEnabled == false)
        #expect(controller.upcomingEvents.isEmpty)
    }
}
