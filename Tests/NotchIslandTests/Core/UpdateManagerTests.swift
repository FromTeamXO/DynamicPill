import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct UpdateManagerTests {
    @Test func semVerParsingAndOrdering() {
        let v311 = SemVer(parsing: "v3.11.0")
        let v312 = SemVer(parsing: "3.12.0")
        let v312Pre = SemVer(parsing: "v3.12.0-beta.1")
        let v312Build = SemVer(parsing: "3.12.0+build.42")

        #expect(v311 == SemVer(major: 3, minor: 11, patch: 0))
        #expect(v312 == SemVer(major: 3, minor: 12, patch: 0))
        #expect(v312Pre == v312)
        #expect(v312Build == v312)
        #expect(v311! < v312!)
        #expect(!(v312! < v311!))

        #expect(SemVer(parsing: "") == nil)
        #expect(SemVer(parsing: "v") == nil)
        #expect(SemVer(parsing: "3.12") == nil)
        #expect(SemVer(parsing: "3.12.0.1") == nil)
        #expect(SemVer(parsing: "abc") == nil)
        #expect(SemVer(parsing: "3.-1.0") == nil)
    }

    @Test func decodesGitHubReleaseAndHandlesMissingChecksum() throws {
        let fullJSON = """
        {
          "tag_name": "v3.12.0",
          "name": "Dynamic Pill 3.12.0",
          "body": "Auto-update support",
          "html_url": "https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.12.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Dynamic-Pill-3.12.0-arm64.dmg",
              "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg"
            },
            {
              "name": "Dynamic-Pill-3.12.0-arm64.dmg.sha256",
              "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg.sha256"
            }
          ]
        }
        """.data(using: .utf8)!

        let release = try UpdateManager.decodeRelease(from: fullJSON)
        #expect(release.version == SemVer(major: 3, minor: 12, patch: 0))
        #expect(release.dmgFileName == "Dynamic-Pill-3.12.0-arm64.dmg")
        #expect(release.canInstallInApp == true)

        let noChecksumJSON = """
        {
          "tag_name": "v3.12.0",
          "name": "Dynamic Pill 3.12.0",
          "body": "Notes",
          "html_url": "https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.12.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "Dynamic-Pill-3.12.0-arm64.dmg",
              "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!

        let noChecksumRelease = try UpdateManager.decodeRelease(from: noChecksumJSON)
        #expect(noChecksumRelease.sha256URL == nil)
        #expect(noChecksumRelease.canInstallInApp == false)

        let draftJSON = """
        {
          "tag_name": "v3.12.0",
          "html_url": "https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.12.0",
          "draft": true,
          "prerelease": false,
          "assets": [
            {
              "name": "Dynamic-Pill-3.12.0-arm64.dmg",
              "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        #expect(throws: UpdateError.self) {
            _ = try UpdateManager.decodeRelease(from: draftJSON)
        }

        let prereleaseJSON = """
        {
          "tag_name": "v3.12.0",
          "html_url": "https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.12.0",
          "draft": false,
          "prerelease": true,
          "assets": [
            {
              "name": "Dynamic-Pill-3.12.0-arm64.dmg",
              "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        #expect(throws: UpdateError.self) {
            _ = try UpdateManager.decodeRelease(from: prereleaseJSON)
        }
    }

    @Test func parseSHA256Formats() {
        let validHex = String(repeating: "a1b2c3d4", count: 8)
        let upperHex = validHex.uppercased()

        #expect(UpdateManager.parseSHA256("\(validHex)  Dynamic-Pill-3.12.0-arm64.dmg\n", expectedFileName: "Dynamic-Pill-3.12.0-arm64.dmg") == validHex)
        #expect(UpdateManager.parseSHA256("\(upperHex)  *Dynamic-Pill-3.12.0-arm64.dmg", expectedFileName: "Dynamic-Pill-3.12.0-arm64.dmg") == validHex)
        #expect(UpdateManager.parseSHA256("  \(validHex)  \n", expectedFileName: "Dynamic-Pill-3.12.0-arm64.dmg") == validHex)
        #expect(UpdateManager.parseSHA256("\(validHex)  Other-File.dmg", expectedFileName: "Dynamic-Pill-3.12.0-arm64.dmg") == nil)
        #expect(UpdateManager.parseSHA256("zzzz  Dynamic-Pill-3.12.0-arm64.dmg", expectedFileName: "Dynamic-Pill-3.12.0-arm64.dmg") == nil)
        #expect(UpdateManager.parseSHA256("abcd", expectedFileName: "Dynamic-Pill-3.12.0-arm64.dmg") == nil)
    }

    @Test func hostAllowlistAndSchemeValidation() {
        #expect(UpdateManager.isAllowedURL(URL(string: "https://api.github.com/repos/FromTeamXO/DynamicPill/releases/latest")))
        #expect(UpdateManager.isAllowedURL(URL(string: "https://github.com/FromTeamXO/DynamicPill/releases")))
        #expect(UpdateManager.isAllowedURL(URL(string: "https://objects.githubusercontent.com/some/file.dmg")))
        #expect(UpdateManager.isAllowedURL(URL(string: "https://release-assets.githubusercontent.com/some/file.dmg")))

        #expect(!UpdateManager.isAllowedURL(URL(string: "http://api.github.com/repos/FromTeamXO/DynamicPill/releases/latest")))
        #expect(!UpdateManager.isAllowedURL(URL(string: "https://evil.example.com/release.dmg")))
        #expect(!UpdateManager.isAllowedURL(URL(string: "https://github.com.evil.com/release.dmg")))
        #expect(!UpdateManager.isAllowedURL(nil))
    }

    @Test func mockedCheckUpdateAndSkippedVersion() async throws {
        let suiteName = "UpdateManagerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let session = makeMockSession { request in
            let json = """
            {
              "tag_name": "v3.12.0",
              "name": "Dynamic Pill 3.12.0",
              "body": "Bug fixes",
              "html_url": "https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.12.0",
              "draft": false,
              "prerelease": false,
              "assets": [
                {
                  "name": "Dynamic-Pill-3.12.0-arm64.dmg",
                  "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg"
                },
                {
                  "name": "Dynamic-Pill-3.12.0-arm64.dmg.sha256",
                  "browser_download_url": "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg.sha256"
                }
              ]
            }
            """.data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, json)
        }

        let manager = UpdateManager(
            currentVersion: "3.11.0",
            defaults: defaults,
            session: session,
            startAutoCheck: false
        )

        manager.checkForUpdates(userInitiated: true)
        try await waitUntil {
            if case .available = manager.phase { return true }
            return false
        }

        guard case .available(let release) = manager.phase else {
            Issue.record("Expected .available phase")
            return
        }
        #expect(release.version == SemVer(major: 3, minor: 12, patch: 0))
        #expect(manager.isUpdateReadyToPrompt == true)
        #expect(manager.lastUpdateCheckAt != nil)

        manager.skipUpdate(release)
        #expect(manager.skippedUpdateVersion == "3.12.0")
        #expect(manager.isUpdateReadyToPrompt == false)
        #expect(manager.shouldShowBanner == false)

        // Manual check clears skipped state for the same version.
        manager.checkForUpdates(userInitiated: true)
        try await waitUntil {
            manager.isUpdateReadyToPrompt
        }
        #expect(manager.skippedUpdateVersion == nil)
    }

    @Test func redirectToDisallowedHostIsRejected() async throws {
        let session = makeMockSession { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 302,
                httpVersion: nil,
                headerFields: ["Location": "https://evil.example.com/payload.json"]
            )!
            return (response, Data())
        }

        let manager = UpdateManager(
            currentVersion: "3.11.0",
            defaults: nil,
            session: session,
            startAutoCheck: false
        )

        manager.checkForUpdates(userInitiated: true)
        try await waitUntil {
            if case .error = manager.phase { return true }
            return false
        }

        if case .error(let message, _) = manager.phase {
            #expect(message.contains("untrusted") || message.contains("HTTP 302"))
        } else {
            Issue.record("Expected .error phase on disallowed redirect")
        }
    }

    @Test func sha256MismatchCleansUpDownloadedFile() async throws {
        // An installed copy can have an existing download in the same temporary directory.
        let existing = Set(try FileManager.default.contentsOfDirectory(
            atPath: FileManager.default.temporaryDirectory.path
        ))
        let dmgBytes = Data("fake-dmg-payload".utf8)
        let wrongHash = String(repeating: "0", count: 64)
        let dmgURL = URL(string: "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg")!
        let shaURL = URL(string: "https://github.com/FromTeamXO/DynamicPill/releases/download/v3.12.0/Dynamic-Pill-3.12.0-arm64.dmg.sha256")!

        let session = makeMockSession { request in
            if request.url == shaURL {
                let data = "\(wrongHash)  Dynamic-Pill-3.12.0-arm64.dmg\n".data(using: .utf8)!
                let response = HTTPURLResponse(url: shaURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, data)
            }
            if request.url == dmgURL {
                let response = HTTPURLResponse(url: dmgURL, statusCode: 200, httpVersion: nil, headerFields: [
                    "Content-Length": "\(dmgBytes.count)"
                ])!
                return (response, dmgBytes)
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }

        let manager = UpdateManager(
            currentVersion: "3.11.0",
            defaults: nil,
            session: session,
            startAutoCheck: false
        )

        let release = ReleaseInfo(
            version: SemVer(major: 3, minor: 12, patch: 0),
            tagName: "v3.12.0",
            title: "Dynamic Pill 3.12.0",
            releaseNotes: "Notes",
            htmlURL: URL(string: "https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.12.0")!,
            dmgURL: dmgURL,
            dmgFileName: "Dynamic-Pill-3.12.0-arm64.dmg",
            sha256URL: shaURL
        )

        manager.downloadAndInstall(release)
        try await waitUntil {
            if case .error = manager.phase { return true }
            return false
        }

        if case .error(let message, _) = manager.phase {
            #expect(message.contains("SHA-256"))
        } else {
            Issue.record("Expected .error phase on SHA-256 mismatch")
        }

        let leftover = try FileManager.default.contentsOfDirectory(
            at: FileManager.default.temporaryDirectory,
            includingPropertiesForKeys: nil
        ).filter { $0.lastPathComponent.hasPrefix("DynamicPill-Update-") && !existing.contains($0.lastPathComponent) }
        #expect(leftover.isEmpty)
    }

    @Test func activityModelDoesNotAutoCheckWhenDefaultsIsNil() {
        let model = ActivityModel(defaults: nil, media: MediaRemoteController(observeSystem: false))
        #expect(model.hasAvailableUpdate == false)
        #expect(model.updater.phase == .idle)
    }

    @Test func autoCheckRespects24HourThrottle() {
        let suiteName = "UpdateManagerThrottle-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Checked 1 hour ago -> should NOT auto-check.
        let oneHourAgo = Date().addingTimeInterval(-3600)
        defaults.set(oneHourAgo.timeIntervalSince1970, forKey: "lastUpdateCheckAt")
        let recent = UpdateManager(currentVersion: "3.11.0", defaults: defaults, startAutoCheck: false)
        #expect(recent.shouldRunAutoCheckNow == false)

        // Checked 25 hours ago -> should auto-check.
        let twentyFiveHoursAgo = Date().addingTimeInterval(-90_000)
        defaults.set(twentyFiveHoursAgo.timeIntervalSince1970, forKey: "lastUpdateCheckAt")
        let stale = UpdateManager(currentVersion: "3.11.0", defaults: defaults, startAutoCheck: false)
        #expect(stale.shouldRunAutoCheckNow == true)

        // Disabled -> should NOT auto-check.
        stale.setAutoCheckUpdates(false)
        #expect(stale.shouldRunAutoCheckNow == false)
    }

    // MARK: - Helpers

    private func waitUntil(timeoutSeconds: Double = 3.0, condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() {
            if Date() >= deadline {
                Issue.record("Timed out waiting for condition")
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func makeMockSession(handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)) -> URLSession {
        let id = UUID().uuidString
        MockURLProtocol.register(id: id, handler: handler)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        config.httpAdditionalHeaders = ["X-Mock-Session-ID": id]
        return URLSession(configuration: config)
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlers: [String: Handler] = [:]

    static func register(id: String, handler: @escaping Handler) {
        lock.lock()
        handlers[id] = handler
        lock.unlock()
    }

    private static func handler(for request: URLRequest) -> Handler? {
        guard let id = request.value(forHTTPHeaderField: "X-Mock-Session-ID") else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return handlers[id]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            if (300...399).contains(response.statusCode),
               let location = response.value(forHTTPHeaderField: "Location"),
               let redirectURL = URL(string: location) {
                var redirectRequest = request
                redirectRequest.url = redirectURL
                client?.urlProtocol(self, wasRedirectedTo: redirectRequest, redirectResponse: response)
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            if !data.isEmpty {
                client?.urlProtocol(self, didLoad: data)
            }
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
