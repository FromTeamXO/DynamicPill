import Foundation

struct RecognizedMeetingApp: Equatable, Sendable {
    let bundleID: String
    let displayName: String
    let symbol: String
}

/// Tracks active live meetings/calls strictly from existing public mic/camera sensor events.
/// Zero private APIs, zero purple dot, and zero polling timers when idle.
@MainActor
final class LiveMeetingStudioController: ObservableObject {
    nonisolated static let knownMeetingApps: [RecognizedMeetingApp] = [
        RecognizedMeetingApp(bundleID: "us.zoom.xos", displayName: "Zoom", symbol: "video.fill"),
        RecognizedMeetingApp(bundleID: "com.apple.FaceTime", displayName: "FaceTime", symbol: "video.fill"),
        RecognizedMeetingApp(bundleID: "com.microsoft.teams", displayName: "Microsoft Teams", symbol: "person.2.wave.2.fill"),
        RecognizedMeetingApp(bundleID: "com.microsoft.teams2", displayName: "Microsoft Teams", symbol: "person.2.wave.2.fill"),
        RecognizedMeetingApp(bundleID: "com.cisco.webexmeetingsapp", displayName: "Webex", symbol: "video.fill"),
        RecognizedMeetingApp(bundleID: "com.webex.meetingmanager", displayName: "Webex", symbol: "video.fill"),
        RecognizedMeetingApp(bundleID: "com.tinyspeck.slackmacgap", displayName: "Slack Huddle", symbol: "headphones"),
        RecognizedMeetingApp(bundleID: "com.hnc.Discord", displayName: "Discord", symbol: "headphones"),
        RecognizedMeetingApp(bundleID: "com.google.Chrome", displayName: "Browser Call", symbol: "globe"),
        RecognizedMeetingApp(bundleID: "com.apple.Safari", displayName: "Browser Call", symbol: "globe"),
        RecognizedMeetingApp(bundleID: "company.thebrowser.Browser", displayName: "Browser Call", symbol: "globe"),
        RecognizedMeetingApp(bundleID: "com.brave.Browser", displayName: "Browser Call", symbol: "globe"),
        RecognizedMeetingApp(bundleID: "com.microsoft.edgemac", displayName: "Browser Call", symbol: "globe"),
        RecognizedMeetingApp(bundleID: "org.mozilla.firefox", displayName: "Browser Call", symbol: "globe")
    ]

    nonisolated private static let appsByLowercasedID: [String: RecognizedMeetingApp] = Dictionary(
        uniqueKeysWithValues: knownMeetingApps.map { ($0.bundleID.lowercased(), $0) }
    )

    @Published private(set) var isInCall: Bool = false
    @Published private(set) var activeCallAppName: String?
    @Published private(set) var activeCallBundleID: String?
    @Published private(set) var activeCallSymbol: String = "video.fill"
    @Published private(set) var callStartedAt: Date?

    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    nonisolated static func recognizeMeetingApp(bundleID: String) -> RecognizedMeetingApp? {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        return appsByLowercasedID[trimmed]
    }

    nonisolated static func formatElapsed(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    func elapsedLabel(now: Date? = nil) -> String {
        guard let started = callStartedAt else { return "0:00" }
        let reference = now ?? self.now()
        return Self.formatElapsed(reference.timeIntervalSince(started))
    }

    /// Updates active call status from mic/camera edge state and running/active bundle IDs.
    /// Keeps `callStartedAt` stable across mic mutes and unmutes while the call remains active.
    func ingestSensorState(isMicActive: Bool, isCameraActive: Bool, activeBundleIDs: [String]) {
        let matched = (isMicActive || isCameraActive)
            ? activeBundleIDs.compactMap { Self.recognizeMeetingApp(bundleID: $0) }.first
            : nil

        guard let matched else {
            if isInCall || callStartedAt != nil || activeCallAppName != nil || activeCallBundleID != nil {
                reset()
            }
            return
        }

        if !isInCall {
            isInCall = true
            callStartedAt = now()
        }
        if activeCallAppName != matched.displayName {
            activeCallAppName = matched.displayName
        }
        if activeCallBundleID != matched.bundleID {
            activeCallBundleID = matched.bundleID
        }
        if activeCallSymbol != matched.symbol {
            activeCallSymbol = matched.symbol
        }
    }

    func reset() {
        isInCall = false
        activeCallAppName = nil
        activeCallBundleID = nil
        activeCallSymbol = "video.fill"
        callStartedAt = nil
    }
}
