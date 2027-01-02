import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 2 — LocalDeveloperAPI")
@MainActor
struct LocalDeveloperAPITests {
    @Test("Defaults off, clamps ports, and regenerates distinct 64-hex tokens")
    func defaultsPortAndToken() {
        let (suiteName, defaults) = makeTestDefaults("devapi")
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
