import CoreGraphics
import Foundation
import Testing
@testable import NotchIsland

private func makeWave2TempDirectory(prefix: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeWave2Defaults(_ prefix: String) -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.dev.NotchIsland.tests.\(prefix).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (suiteName, defaults)
}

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
        let (suiteName, defaults) = makeWave2Defaults("calendar")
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

@Suite("Wave 2 — CameraMirrorController")
@MainActor
struct CameraMirrorControllerTests {
    @Test("Denied authorization keeps capture stopped while exposing denied state")
    func deniedAuthPreventsCapture() {
        let controller = CameraMirrorController(authStatusProvider: { .denied }, startHardware: false)
        #expect(controller.permissionState == .denied)
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)

        controller.open()
        #expect(controller.permissionState == .denied)
        #expect(controller.isRunning == false)
        #expect(controller.isOpen == true) // keeps denied-permission settings overlay visible
        #expect(controller.errorMessage == nil)

        controller.close()
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)
    }

    @Test("Authorized controller opens cleanly without hardware and closes idempotently")
    func authorizedOpenAndIdempotentClose() {
        let controller = CameraMirrorController(authStatusProvider: { .authorized }, startHardware: false)
        controller.toggle()
        #expect(controller.isOpen == true)
        #expect(controller.isRunning == true)
        #expect(controller.errorMessage == nil)

        controller.close()
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)

        controller.close() // idempotent second call
        #expect(controller.isOpen == false)
        #expect(controller.isRunning == false)
    }
}

@Suite("Wave 2 — WindowSnapper")
@MainActor
struct WindowSnapperTests {
    @Test("targetFrame calculates all 6 zones accurately on secondary display with non-zero origin")
    func targetFrameGeometry() {
        let visible = CGRect(x: 1920, y: 120, width: 1440, height: 900)
        #expect(WindowSnapper.targetFrame(for: .leftHalf, in: visible) == CGRect(x: 1920, y: 120, width: 720, height: 900))
        #expect(WindowSnapper.targetFrame(for: .rightHalf, in: visible) == CGRect(x: 2640, y: 120, width: 720, height: 900))
        #expect(WindowSnapper.targetFrame(for: .bottomHalf, in: visible) == CGRect(x: 1920, y: 120, width: 1440, height: 450))
        #expect(WindowSnapper.targetFrame(for: .topHalf, in: visible) == CGRect(x: 1920, y: 570, width: 1440, height: 450))
        #expect(WindowSnapper.targetFrame(for: .maximize, in: visible) == visible)
        #expect(WindowSnapper.targetFrame(for: .center70, in: visible) == CGRect(x: 2136, y: 210, width: 1008, height: 720))
    }

    @Test("appKitToAXRect flips bottom-left AppKit Y to top-left AX Y")
    func coordinateConversion() {
        let appKit = CGRect(x: 100, y: 200, width: 500, height: 300)
        let ax = WindowSnapper.appKitToAXRect(appKit, primaryScreenMaxY: 982)
        #expect(ax == CGRect(x: 100, y: 482, width: 500, height: 300))
    }

    @Test("snapFrontmostWindow fails closed when untrusted and records lastSnapZone when allowed")
    func trustGatingAndApplyHandler() {
        let denied = WindowSnapper(trustCheck: { false }) { _ in true }
        #expect(denied.snapFrontmostWindow(to: .leftHalf) == false)
        #expect(denied.permissionDenied == true)
        #expect(denied.lastSnapZone == nil)
        #expect(denied.lastError == "Accessibility permission required")

        var appliedZones: [WindowSnapZone] = []
        let allowed = WindowSnapper(trustCheck: { true }) { zone in
            appliedZones.append(zone)
            return true
        }
        #expect(allowed.snapFrontmostWindow(to: .center70) == true)
        #expect(allowed.permissionDenied == false)
        #expect(allowed.lastSnapZone == .center70)
        #expect(allowed.lastError == nil)
        #expect(appliedZones == [.center70])
    }
}

@Suite("Wave 2 — AIUsageTracker")
@MainActor
struct AIUsageTrackerTests {
    @Test("Parses Claude and Codex JSONL tolerating malformed lines and avoiding cumulative double counting")
    func jsonlParsingAndCostEstimate() {
        let claudeSample = """
        {"message":{"usage":{"input_tokens":1000,"output_tokens":200,"cache_read_input_tokens":500}}}
        {not valid json
        {"message":{"usage":{"input_tokens":500,"output_tokens":300,"cache_read_input_tokens":100}}}
        {"message":{"usage":{"input_tokens":true,"output_tokens":-50}}}
        """
        let claude = AIUsageTracker.parseClaudeJSONL(Data(claudeSample.utf8))
        #expect(claude.input == 1500)
        #expect(claude.output == 500)
        #expect(claude.cacheRead == 600)

        let cost = AIUsageTracker.estimateClaudeCostUSD(input: 1_000_000, output: 100_000, cacheRead: 1_000_000)
        #expect(abs(cost - 4.8) < 0.0001)

        let codexSample = """
        {"payload":{"info":{"last_token_usage":{"input_tokens":120,"output_tokens":40,"cached_input_tokens":30}}}}
        {"payload":{"info":{"total_token_usage":{"input_tokens":500,"output_tokens":100,"cached_input_tokens":50}}}}
        {"payload":{"info":{"total_token_usage":{"input_tokens":800,"output_tokens":160,"cached_input_tokens":90}}}}
        corrupt line
        """
        let codex = AIUsageTracker.parseCodexJSONL(Data(codexSample.utf8))
        #expect(codex.input == 920)
        #expect(codex.output == 200)
        #expect(codex.cacheRead == 120)
    }

    @Test("refresh scans isolated home directory, skips symlinks, and reports Cursor/Copilot honestly")
    func refreshIsolatedDirectory() async throws {
        let home = try makeWave2TempDirectory(prefix: "ai-usage-home")
        defer { try? FileManager.default.removeItem(at: home) }
        let fm = FileManager.default

        let claudeProject = home.appendingPathComponent(".claude/projects/demo", isDirectory: true)
        try fm.createDirectory(at: claudeProject, withIntermediateDirectories: true)
        let claudeFile = claudeProject.appendingPathComponent("session.jsonl")
        try Data(#"{"message":{"usage":{"input_tokens":400,"output_tokens":100,"cache_read_input_tokens":50}}}"#.utf8)
            .write(to: claudeFile)

        // Create an outside target and a symlink inside Claude projects — must be skipped.
        let outsideTarget = home.appendingPathComponent("outside.jsonl")
        try Data(#"{"message":{"usage":{"input_tokens":99999,"output_tokens":99999}}}"#.utf8)
            .write(to: outsideTarget)
        let symlinkPath = claudeProject.appendingPathComponent("symlink.jsonl")
        try fm.createSymbolicLink(at: symlinkPath, withDestinationURL: outsideTarget)

        let codexDir = home.appendingPathComponent(".codex/sessions", isDirectory: true)
        try fm.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let codexFile = codexDir.appendingPathComponent("rollout.jsonl")
        try Data(#"{"token_count":{"last_token_usage":{"input_tokens":200,"output_tokens":80,"cached_input_tokens":20}}}"#.utf8)
            .write(to: codexFile)

        let copilotConfig = home.appendingPathComponent(".config/github-copilot", isDirectory: true)
        try fm.createDirectory(at: copilotConfig, withIntermediateDirectories: true)

        let antigravityDir = home.appendingPathComponent(".gemini/antigravity", isDirectory: true)
        try fm.createDirectory(at: antigravityDir, withIntermediateDirectories: true)

        let tracker = AIUsageTracker(homeDirectory: home, defaults: nil)
        await tracker.refresh()

        let byID = Dictionary(uniqueKeysWithValues: tracker.providers.map { ($0.id, $0) })
        let claude = try #require(byID[AIProviderID.claudeCode.rawValue])
        #expect(claude.totalObservedTokens == 550)
        if case .observedLocal(let i, let o, let c, let sessions, let est) = claude.status {
            #expect(i == 400)
            #expect(o == 100)
            #expect(c == 50)
            #expect(sessions == 1)
            #expect(est != nil)
        } else {
            Issue.record("Expected Claude observedLocal status")
        }

        let codex = try #require(byID[AIProviderID.codex.rawValue])
        #expect(codex.totalObservedTokens == 300)

        let copilot = try #require(byID[AIProviderID.copilot.rawValue])
        #expect(copilot.status == .detectedNoLogs)
        #expect(copilot.totalObservedTokens == 0)

        let antigravity = try #require(byID[AIProviderID.antigravity.rawValue])
        #expect(antigravity.title == "Antigravity")
        #expect(antigravity.status == .detectedNoLogs)
        #expect(antigravity.totalObservedTokens == 0)

        let cursor = try #require(byID[AIProviderID.cursor.rawValue])
        #expect(cursor.totalObservedTokens == 0)
        #expect(cursor.status == .detectedNoLogs || cursor.status == .notDetected)
    }

    @Test("Supports custom providers with JSONL scanning, manual entries, sanitization, and persistence")
    func customProvidersCRUDAndParsing() async throws {
        let home = try makeWave2TempDirectory(prefix: "ai-usage-custom")
        defer { try? FileManager.default.removeItem(at: home) }
        let (suiteName, defaults) = makeWave2Defaults("ai-usage-custom")
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let fm = FileManager.default

        #expect(AIUsageTracker.sanitizedCustomName("   \n  ") == nil)
        #expect(AIUsageTracker.sanitizedCustomName("  Gemini CLI  ") == "Gemini CLI")
        #expect(AIUsageTracker.sanitizedCustomName(String(repeating: "A", count: 60))?.count == 40)
        #expect(AIUsageTracker.sanitizedSymbol("bolt.fill") == "bolt.fill")
        #expect(AIUsageTracker.sanitizedSymbol("invalid.symbol.name") == "cpu.fill")

        let genericSample = """
        {"usage":{"prompt_tokens":300,"completion_tokens":120,"cached_input_tokens":50}}
        {"message":{"usage":{"input_tokens":200,"output_tokens":80,"cache_read_input_tokens":40}}}
        {"token_count":{"last_token_usage":{"input_tokens":100,"output_tokens":50,"cached_input_tokens":10}}}
        {"usage":{"prompt_tokens":true,"completion_tokens":-99}}
        {broken json
        """
        let generic = AIUsageTracker.parseGenericJSONL(Data(genericSample.utf8))
        #expect(generic.input == 600)
        #expect(generic.output == 250)
        #expect(generic.cacheRead == 100)

        let customLogsDir = home.appendingPathComponent("custom-logs", isDirectory: true)
        try fm.createDirectory(at: customLogsDir, withIntermediateDirectories: true)
        try Data(#"{"usage":{"prompt_tokens":150,"completion_tokens":75}}"#.utf8)
            .write(to: customLogsDir.appendingPathComponent("usage.jsonl"))
        let outsideTarget = home.appendingPathComponent("outside-custom.jsonl")
        try Data(#"{"usage":{"prompt_tokens":88888,"completion_tokens":88888}}"#.utf8)
            .write(to: outsideTarget)
        try fm.createSymbolicLink(
            at: customLogsDir.appendingPathComponent("link.jsonl"),
            withDestinationURL: outsideTarget
        )

        let tracker = AIUsageTracker(homeDirectory: home, defaults: defaults)
        #expect(tracker.addCustomProvider(name: "   ") == nil)

        let logConfig = try #require(tracker.addCustomProvider(
            name: "Gemini CLI",
            symbol: "bolt.fill",
            logFolderPath: customLogsDir.path
        ))
        let manualConfig = try #require(tracker.addCustomProvider(
            name: "Ollama Local",
            symbol: "not.allowed",
            manualInputTokens: 1200,
            manualOutputTokens: 300,
            manualNote: "Local M-series estimate"
        ))
        #expect(manualConfig.symbol == "cpu.fill")

        await tracker.refresh()
        let byID = Dictionary(uniqueKeysWithValues: tracker.providers.map { ($0.id, $0) })

        let logUsage = try #require(byID["custom.\(logConfig.id.uuidString)"])
        #expect(logUsage.isCustom == true)
        #expect(logUsage.title == "Gemini CLI")
        #expect(logUsage.symbol == "bolt.fill")
        if case .observedLocal(let i, let o, let c, let sessions, let est) = logUsage.status {
            #expect(i == 150)
            #expect(o == 75)
            #expect(c == 0)
            #expect(sessions == 1)
            #expect(est == nil)
        } else {
            Issue.record("Expected custom JSONL observedLocal status")
        }

        let manualUsage = try #require(byID["custom.\(manualConfig.id.uuidString)"])
        #expect(manualUsage.totalObservedTokens == 1500)
        #expect(manualUsage.detailNote == "Local M-series estimate")

        // Persistence round-trip + update + remove.
        let reloaded = AIUsageTracker(homeDirectory: home, defaults: defaults)
        #expect(reloaded.customProviders.count == 2)
        #expect(reloaded.customProviderConfig(for: logConfig.id)?.name == "Gemini CLI")

        var updated = manualConfig
        updated.name = "Ollama Pro"
        updated.manualInputTokens = 2000
        reloaded.updateCustomProvider(updated)
        #expect(reloaded.customProviderConfig(for: manualConfig.id)?.name == "Ollama Pro")
        #expect(reloaded.customProviderConfig(for: manualConfig.id)?.manualInputTokens == 2000)

        reloaded.removeCustomProvider(id: logConfig.id)
        #expect(reloaded.customProviders.count == 1)
        #expect(reloaded.customProviderConfig(for: logConfig.id) == nil)
    }
}

@Suite("Wave 2 — LocalDeveloperAPI")
@MainActor
struct LocalDeveloperAPITests {
    @Test("Defaults off, clamps ports, and regenerates distinct 64-hex tokens")
    func defaultsPortAndToken() {
        let (suiteName, defaults) = makeWave2Defaults("devapi")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(LocalDeveloperAPI.clampedPort(80) == 1024)
        #expect(LocalDeveloperAPI.clampedPort(41920) == 41920)
        #expect(LocalDeveloperAPI.clampedPort(65535) == 65535)

        let api = LocalDeveloperAPI(defaults: defaults)
        #expect(api.isEnabled == false)
        #expect(api.isRunning == false)

        let firstToken = api.bearerToken
        #expect(firstToken.count == 64)
        api.regenerateToken()
        #expect(api.bearerToken.count == 64)
        #expect(api.bearerToken != firstToken)
    }

    @Test("constantTimeEquals and sanitizedSymbol enforce security boundaries")
    func securityHelpers() {
        #expect(LocalDeveloperAPI.constantTimeEquals("abc123", "abc123") == true)
        #expect(LocalDeveloperAPI.constantTimeEquals("abc123", "abc124") == false)
        #expect(LocalDeveloperAPI.constantTimeEquals("abc", "abcd") == false)
        #expect(LocalDeveloperAPI.constantTimeEquals("", "") == true)

        #expect(LocalDeveloperAPI.sanitizedSymbol("bell.badge_1") == "bell.badge_1")
        #expect(LocalDeveloperAPI.sanitizedSymbol("../../bad") == "sparkles")
        #expect(LocalDeveloperAPI.sanitizedSymbol("bell;rm -rf /") == "sparkles")
        #expect(LocalDeveloperAPI.sanitizedSymbol(String(repeating: "a", count: 49)) == "sparkles")
        #expect(LocalDeveloperAPI.sanitizedSymbol("   ") == "sparkles")
        #expect(LocalDeveloperAPI.sanitizedSymbol(nil) == "sparkles")
    }

    @Test("parseNotificationJSON validates size, blank title, truncation, and duration bounds")
    func parseNotificationPayload() {
        let valid = Data(#"{"title":"  Build Green  ","subtitle":"  All tests passed  ","symbol":"checkmark.circle","duration":25}"#.utf8)
        let parsed = LocalDeveloperAPI.parseNotificationJSON(valid)
        #expect(parsed?.title == "Build Green")
        #expect(parsed?.subtitle == "All tests passed")
        #expect(parsed?.symbol == "checkmark.circle")
        #expect(parsed?.duration == 10.0)

        let shortDuration = Data(#"{"title":"Ping","duration":0.1}"#.utf8)
        #expect(LocalDeveloperAPI.parseNotificationJSON(shortDuration)?.duration == 0.8)

        let longTitle = String(repeating: "T", count: 200)
        let longSub = String(repeating: "S", count: 250)
        let longData = Data(#"{"title":"\#(longTitle)","subtitle":"\#(longSub)"}"#.utf8)
        let truncated = LocalDeveloperAPI.parseNotificationJSON(longData)
        #expect(truncated?.title.count == 120)
        #expect(truncated?.subtitle?.count == 160)

        let blankTitle = Data(#"{"title":"   "}"#.utf8)
        #expect(LocalDeveloperAPI.parseNotificationJSON(blankTitle) == nil)

        let oversized = Data(repeating: 0x20, count: LocalDeveloperAPI.maxBodyBytes + 1)
        #expect(LocalDeveloperAPI.parseNotificationJSON(oversized) == nil)
    }

    @Test("routeHTTPRequest enforces auth, methods, validation, and status codes")
    func httpRouting() {
        let token = String(repeating: "a", count: 64)
        let validBody = Data(#"{"title":"Deploy Ready","symbol":"rocket.fill","duration":2.5}"#.utf8)

        let health = LocalDeveloperAPI.routeHTTPRequest(
            method: "GET",
            path: "/v1/health",
            authHeader: nil,
            body: Data(),
            expectedToken: token
        )
        #expect(health.status == 200)
        #expect(health.notification == nil)

        let healthWrongMethod = LocalDeveloperAPI.routeHTTPRequest(
            method: "POST",
            path: "/v1/health",
            authHeader: nil,
            body: Data(),
            expectedToken: token
        )
        #expect(healthWrongMethod.status == 405)

        let missingAuth = LocalDeveloperAPI.routeHTTPRequest(
            method: "POST",
            path: "/v1/notify",
            authHeader: nil,
            body: validBody,
            expectedToken: token
        )
        #expect(missingAuth.status == 401)
        #expect(missingAuth.notification == nil)

        let wrongAuth = LocalDeveloperAPI.routeHTTPRequest(
            method: "POST",
            path: "/v1/notify",
            authHeader: "Bearer \(String(repeating: "b", count: 64))",
            body: validBody,
            expectedToken: token
        )
        #expect(wrongAuth.status == 401)

        let accepted = LocalDeveloperAPI.routeHTTPRequest(
            method: "POST",
            path: "/v1/notify",
            authHeader: "Bearer \(token)",
            body: validBody,
            expectedToken: token
        )
        #expect(accepted.status == 202)
        #expect(accepted.notification?.title == "Deploy Ready")
        #expect(accepted.notification?.symbol == "rocket.fill")

        let badJSON = LocalDeveloperAPI.routeHTTPRequest(
            method: "POST",
            path: "/v1/notify",
            authHeader: "Bearer \(token)",
            body: Data("{nope".utf8),
            expectedToken: token
        )
        #expect(badJSON.status == 400)

        let wrongMethod = LocalDeveloperAPI.routeHTTPRequest(
            method: "GET",
            path: "/v1/notify",
            authHeader: "Bearer \(token)",
            body: Data(),
            expectedToken: token
        )
        #expect(wrongMethod.status == 405)

        let notFound = LocalDeveloperAPI.routeHTTPRequest(
            method: "GET",
            path: "/v1/unknown",
            authHeader: nil,
            body: Data(),
            expectedToken: token
        )
        #expect(notFound.status == 404)
    }
}
