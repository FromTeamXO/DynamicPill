import AppKit
import CryptoKit
import Darwin
import Foundation

struct SemVer: Comparable, Sendable, Equatable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int

    var description: String { "\(major).\(minor).\(patch)" }

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        // Strip optional pre-release ("-...") or build ("+...") metadata cleanly.
        if let suffixIndex = trimmed.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            trimmed = String(trimmed[..<suffixIndex])
        }

        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }

        var nums: [Int] = []
        nums.reserveCapacity(3)
        for part in parts {
            guard !part.isEmpty,
                  part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(part) else {
                return nil
            }
            nums.append(value)
        }
        self.major = nums[0]
        self.minor = nums[1]
        self.patch = nums[2]
    }

    static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

struct ReleaseInfo: Equatable, Sendable {
    let version: SemVer
    let tagName: String
    let title: String
    let releaseNotes: String
    let htmlURL: URL
    let dmgURL: URL
    let dmgFileName: String
    let sha256URL: URL?

    var canInstallInApp: Bool { sha256URL != nil }
}

enum UpdatePhase: Equatable {
    case idle
    case checking
    case upToDate(Date)
    case available(ReleaseInfo)
    case downloading(ReleaseInfo, progress: Double)
    case verifying(ReleaseInfo)
    case installing(ReleaseInfo)
    case readyInFinder(ReleaseInfo, URL)
    case error(String, releaseURL: URL?)
}

enum UpdateError: LocalizedError {
    case disallowedURL(URL?)
    case invalidResponse(Int)
    case payloadTooLarge(String)
    case invalidReleasePayload
    case noCompatibleAsset
    case missingChecksum
    case invalidChecksumFile
    case checksumMismatch
    case mountFailed(String)
    case appNotFoundInDMG
    case codeSignFailed(String)
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .disallowedURL:
            return "Update blocked: untrusted download host or non-HTTPS URL."
        case .invalidResponse(let code):
            return "Update server returned HTTP \(code)."
        case .payloadTooLarge(let what):
            return "\(what) exceeded the maximum allowed size."
        case .invalidReleasePayload:
            return "Could not parse release information."
        case .noCompatibleAsset:
            return "No compatible Apple Silicon DMG found in the latest release."
        case .missingChecksum:
            return "Release is missing a SHA-256 checksum file."
        case .invalidChecksumFile:
            return "Could not parse the release SHA-256 checksum."
        case .checksumMismatch:
            return "Downloaded DMG failed SHA-256 verification."
        case .mountFailed(let detail):
            return "Could not mount update DMG: \(detail)"
        case .appNotFoundInDMG:
            return "Dynamic Pill.app was not found inside the mounted DMG."
        case .codeSignFailed(let detail):
            return "Code signature verification failed: \(detail)"
        case .installFailed(let detail):
            return "Failed to install update: \(detail)"
        }
    }
}

@MainActor
final class UpdateManager: ObservableObject {
    nonisolated static let allowedHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    ]
    static let defaultReleasesURL = URL(string: "https://api.github.com/repos/FromTeamXO/DynamicPill/releases/latest")!
    static let autoCheckInterval: TimeInterval = 86_400
    static let maxJSONBytes = 1_048_576
    static let maxSHA256Bytes = 4_096
    static let maxDMGBytes = 150 * 1024 * 1024

    private enum Keys {
        static let autoCheckUpdates = "autoCheckUpdates"
        static let lastUpdateCheckAt = "lastUpdateCheckAt"
        static let skippedUpdateVersion = "skippedUpdateVersion"
    }

    @Published private(set) var phase: UpdatePhase = .idle
    @Published private(set) var autoCheckUpdates: Bool
    @Published private(set) var lastUpdateCheckAt: Date?
    @Published private(set) var skippedUpdateVersion: String?

    let currentVersion: String
    private let currentSemVer: SemVer
    private let defaults: UserDefaults?
    private let session: URLSession
    private let releasesURL: URL
    nonisolated(unsafe) private var autoCheckTask: Task<Void, Never>?
    private var activeTask: Task<Void, Never>?

    var isUpdateReadyToPrompt: Bool {
        guard case .available(let release) = phase else { return false }
        return skippedUpdateVersion != release.version.description
    }

    var shouldRunAutoCheckNow: Bool {
        guard autoCheckUpdates else { return false }
        guard let lastUpdateCheckAt else { return true }
        return Date().timeIntervalSince(lastUpdateCheckAt) >= Self.autoCheckInterval
    }

    var shouldShowBanner: Bool {
        switch phase {
        case .available(let release):
            return skippedUpdateVersion != release.version.description
        case .downloading, .verifying, .installing, .readyInFinder:
            return true
        case .idle, .checking, .upToDate, .error:
            return false
        }
    }

    init(
        currentVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
        defaults: UserDefaults? = .standard,
        session: URLSession? = nil,
        releasesURL: URL = UpdateManager.defaultReleasesURL,
        startAutoCheck: Bool = true
    ) {
        self.currentVersion = currentVersion
        self.currentSemVer = SemVer(parsing: currentVersion) ?? SemVer(major: 0, minor: 0, patch: 0)
        self.defaults = defaults
        self.releasesURL = releasesURL

        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.urlCache = nil
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 300
            self.session = URLSession(configuration: config)
        }

        if let defaults, defaults.object(forKey: Keys.autoCheckUpdates) != nil {
            self.autoCheckUpdates = defaults.bool(forKey: Keys.autoCheckUpdates)
        } else {
            self.autoCheckUpdates = true
        }

        if let timestamp = defaults?.object(forKey: Keys.lastUpdateCheckAt) as? Double {
            self.lastUpdateCheckAt = Date(timeIntervalSince1970: timestamp)
        } else if let date = defaults?.object(forKey: Keys.lastUpdateCheckAt) as? Date {
            self.lastUpdateCheckAt = date
        } else {
            self.lastUpdateCheckAt = nil
        }

        self.skippedUpdateVersion = defaults?.string(forKey: Keys.skippedUpdateVersion)

        if startAutoCheck && autoCheckUpdates {
            schedulePostLaunchAutoCheck()
        }
    }

    deinit {
        autoCheckTask?.cancel()
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        autoCheckUpdates = enabled
        defaults?.set(enabled, forKey: Keys.autoCheckUpdates)
        if !enabled {
            autoCheckTask?.cancel()
            autoCheckTask = nil
        }
    }

    func skipUpdate(_ release: ReleaseInfo) {
        let versionString = release.version.description
        skippedUpdateVersion = versionString
        defaults?.set(versionString, forKey: Keys.skippedUpdateVersion)
        objectWillChange.send()
    }

    func dismissReadyInFinder() {
        if case .readyInFinder = phase {
            phase = .idle
        }
    }

    func checkForUpdates(userInitiated: Bool = true) {
        if case .checking = phase { return }
        if case .downloading = phase { return }
        if case .verifying = phase { return }
        if case .installing = phase { return }

        if userInitiated {
            autoCheckTask?.cancel()
            autoCheckTask = nil
        }

        activeTask?.cancel()
        activeTask = Task { [weak self] in
            await self?.performCheck(userInitiated: userInitiated)
        }
    }

    func downloadAndInstall(_ release: ReleaseInfo) {
        guard release.canInstallInApp else {
            phase = .error(UpdateError.missingChecksum.localizedDescription, releaseURL: release.htmlURL)
            return
        }
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            await self?.performDownloadAndInstall(release)
        }
    }

    // MARK: - Auto Check Scheduling

    private func schedulePostLaunchAutoCheck() {
        autoCheckTask?.cancel()
        autoCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, let self else { return }
            guard self.shouldRunAutoCheckNow else { return }
            await self.performCheck(userInitiated: false)
        }
    }

    // MARK: - URL Validation

    nonisolated static func isAllowedURL(_ url: URL?) -> Bool {
        guard let url,
              let scheme = url.scheme?.lowercased(), scheme == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return allowedHosts.contains(host)
    }

    // MARK: - Release Checking

    private func performCheck(userInitiated: Bool) async {
        phase = .checking
        do {
            let data = try await fetchData(from: releasesURL, maxBytes: Self.maxJSONBytes, label: "Release metadata", accept: "application/vnd.github+json")
            let now = Date()
            lastUpdateCheckAt = now
            defaults?.set(now.timeIntervalSince1970, forKey: Keys.lastUpdateCheckAt)

            let release = try Self.decodeRelease(from: data)
            if release.version > currentSemVer {
                if userInitiated && skippedUpdateVersion == release.version.description {
                    skippedUpdateVersion = nil
                    defaults?.removeObject(forKey: Keys.skippedUpdateVersion)
                }
                phase = .available(release)
            } else {
                phase = .upToDate(now)
            }
        } catch is CancellationError {
            if case .checking = phase {
                phase = .idle
            }
        } catch {
            if userInitiated {
                phase = .error(error.localizedDescription, releaseURL: URL(string: "https://github.com/FromTeamXO/DynamicPill/releases/latest"))
            } else {
                phase = .idle
            }
        }
    }

    // MARK: - Download, Verify & Install

    private func performDownloadAndInstall(_ release: ReleaseInfo) async {
        guard let sha256URL = release.sha256URL else {
            phase = .error(UpdateError.missingChecksum.localizedDescription, releaseURL: release.htmlURL)
            return
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DynamicPill-Update-\(UUID().uuidString)", isDirectory: true)
        var dmgFileURL: URL?

        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer {
                try? FileManager.default.removeItem(at: workDir)
            }

            phase = .downloading(release, progress: 0)
            let shaData = try await fetchData(from: sha256URL, maxBytes: Self.maxSHA256Bytes, label: "Checksum file", accept: "text/plain, */*")
            guard let shaString = String(data: shaData, encoding: .utf8),
                  let expectedHash = Self.parseSHA256(shaString, expectedFileName: release.dmgFileName) else {
                throw UpdateError.invalidChecksumFile
            }

            let targetDMG = workDir.appendingPathComponent(release.dmgFileName, isDirectory: false)
            dmgFileURL = targetDMG
            try await streamDownload(from: release.dmgURL, to: targetDMG, maxBytes: Self.maxDMGBytes) { [weak self] progress in
                self?.phase = .downloading(release, progress: progress)
            }

            phase = .verifying(release)
            let actualHash = try await Task.detached(priority: .userInitiated) {
                try Self.computeSHA256(ofFileAt: targetDMG)
            }.value

            guard actualHash == expectedHash else {
                try? FileManager.default.removeItem(at: targetDMG)
                throw UpdateError.checksumMismatch
            }

            phase = .installing(release)
            let bundleURL = Bundle.main.bundleURL
            let canSelfReplace = bundleURL.pathExtension == "app"
                && FileManager.default.isWritableFile(atPath: bundleURL.path)
                && FileManager.default.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path)

            if canSelfReplace {
                try await mountVerifyAndReplace(dmgURL: targetDMG, targetBundleURL: bundleURL, workDir: workDir)
            } else {
                let savedURL = try moveOrCopyToDownloads(dmgURL: targetDMG, preferredName: release.dmgFileName)
                NSWorkspace.shared.activateFileViewerSelecting([savedURL])
                phase = .readyInFinder(release, savedURL)
            }
        } catch is CancellationError {
            if let dmgFileURL { try? FileManager.default.removeItem(at: dmgFileURL) }
            phase = .available(release)
        } catch {
            if let dmgFileURL { try? FileManager.default.removeItem(at: dmgFileURL) }
            phase = .error(error.localizedDescription, releaseURL: release.htmlURL)
        }
    }

    private func mountVerifyAndReplace(dmgURL: URL, targetBundleURL: URL, workDir: URL) async throws {
        let attachResult = try await ProcessHelper.run(
            executable: "/usr/bin/hdiutil",
            arguments: ["attach", "-nobrowse", "-readonly", "-plist", dmgURL.path],
            timeout: 30
        )
        guard attachResult.exitCode == 0 else {
            throw UpdateError.mountFailed(attachResult.stderrSummary)
        }
        guard let mountPoint = Self.parseMountPoint(fromPlistData: attachResult.stdout) else {
            throw UpdateError.mountFailed("No mount point in hdiutil output.")
        }

        defer {
            let mountPath = mountPoint.path
            Task.detached(priority: .utility) {
                _ = try? await ProcessHelper.run(
                    executable: "/usr/bin/hdiutil",
                    arguments: ["detach", mountPath, "-force"],
                    timeout: 15
                )
            }
        }

        let canonicalMount = mountPoint.resolvingSymlinksInPath().standardizedFileURL
        let candidateApp = canonicalMount.appendingPathComponent("Dynamic Pill.app", isDirectory: true)
        let canonicalApp = candidateApp.resolvingSymlinksInPath().standardizedFileURL

        guard canonicalApp.path.hasPrefix(canonicalMount.path + "/") else {
            throw UpdateError.appNotFoundInDMG
        }

        var st = stat()
        guard lstat(canonicalApp.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
            throw UpdateError.appNotFoundInDMG
        }

        let codesignResult = try await ProcessHelper.run(
            executable: "/usr/bin/codesign",
            arguments: ["--verify", "--strict", canonicalApp.path],
            timeout: 30
        )
        guard codesignResult.exitCode == 0 else {
            throw UpdateError.codeSignFailed(codesignResult.stderrSummary)
        }

        let parentDir = targetBundleURL.deletingLastPathComponent()
        let stagedAppURL = parentDir.appendingPathComponent(".DynamicPill-Update-\(UUID().uuidString).app", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: stagedAppURL)
        }

        let dittoResult = try await ProcessHelper.run(
            executable: "/usr/bin/ditto",
            arguments: [canonicalApp.path, stagedAppURL.path],
            timeout: 60
        )
        guard dittoResult.exitCode == 0 else {
            throw UpdateError.installFailed(dittoResult.stderrSummary)
        }

        do {
            _ = try FileManager.default.replaceItemAt(targetBundleURL, withItemAt: stagedAppURL)
        } catch {
            throw UpdateError.installFailed(error.localizedDescription)
        }

        // Relaunch via positional argument with zero shell interpolation.
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 0.5 && open -n \"$1\"", "_", targetBundleURL.path]
        relaunch.standardOutput = FileHandle.nullDevice
        relaunch.standardError = FileHandle.nullDevice
        try relaunch.run()

        NSApp.terminate(nil)
    }

    private func moveOrCopyToDownloads(dmgURL: URL, preferredName: String) throws -> URL {
        let fm = FileManager.default
        let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let targetDir: URL
        if let downloads, fm.isWritableFile(atPath: downloads.path) {
            targetDir = downloads
        } else {
            targetDir = fm.temporaryDirectory
        }

        let destination = uniqueDestinationURL(in: targetDir, fileName: preferredName)
        try fm.copyItem(at: dmgURL, to: destination)
        return destination
    }

    private func uniqueDestinationURL(in directory: URL, fileName: String) -> URL {
        let fm = FileManager.default
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = directory.appendingPathComponent(fileName, isDirectory: false)
        var index = 1
        while fm.fileExists(atPath: candidate.path) {
            let suffixed = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = directory.appendingPathComponent(suffixed, isDirectory: false)
            index += 1
        }
        return candidate
    }

    // MARK: - Networking Helpers

    private func fetchData(from url: URL, maxBytes: Int, label: String, accept: String) async throws -> Data {
        guard Self.isAllowedURL(url) else {
            throw UpdateError.disallowedURL(url)
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("DynamicPill/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let delegate = RedirectGuardDelegate()
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        } catch {
            if let rejected = delegate.rejectedURL {
                throw UpdateError.disallowedURL(rejected)
            }
            throw error
        }
        if let rejected = delegate.rejectedURL {
            throw UpdateError.disallowedURL(rejected)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdateError.invalidReleasePayload
        }
        guard Self.isAllowedURL(httpResponse.url) else {
            throw UpdateError.disallowedURL(httpResponse.url)
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw UpdateError.invalidResponse(httpResponse.statusCode)
        }
        if httpResponse.expectedContentLength > Int64(maxBytes) {
            throw UpdateError.payloadTooLarge(label)
        }

        var data = Data()
        if httpResponse.expectedContentLength > 0 {
            data.reserveCapacity(min(Int(httpResponse.expectedContentLength), maxBytes))
        }
        for try await byte in bytes {
            try Task.checkCancellation()
            if data.count >= maxBytes {
                throw UpdateError.payloadTooLarge(label)
            }
            data.append(byte)
        }
        return data
    }

    private func streamDownload(
        from url: URL,
        to destination: URL,
        maxBytes: Int,
        onProgress: @escaping @MainActor (Double) -> Void
    ) async throws {
        guard Self.isAllowedURL(url) else {
            throw UpdateError.disallowedURL(url)
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 300)
        request.setValue("DynamicPill/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let delegate = RedirectGuardDelegate()
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: delegate)
        } catch {
            if let rejected = delegate.rejectedURL {
                throw UpdateError.disallowedURL(rejected)
            }
            throw error
        }
        if let rejected = delegate.rejectedURL {
            throw UpdateError.disallowedURL(rejected)
        }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw UpdateError.invalidReleasePayload
        }
        guard Self.isAllowedURL(httpResponse.url) else {
            throw UpdateError.disallowedURL(httpResponse.url)
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw UpdateError.invalidResponse(httpResponse.statusCode)
        }
        let expectedLength = httpResponse.expectedContentLength
        if expectedLength > Int64(maxBytes) {
            throw UpdateError.payloadTooLarge("Update DMG")
        }

        let fd = Darwin.open(destination.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else {
            throw UpdateError.installFailed("Unable to create temporary download file.")
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)

        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var totalBytes: Int64 = 0
        var lastReportedProgress = -1.0

        for try await byte in bytes {
            try Task.checkCancellation()
            totalBytes += 1
            if totalBytes > Int64(maxBytes) {
                throw UpdateError.payloadTooLarge("Update DMG")
            }
            buffer.append(byte)
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                if expectedLength > 0 {
                    let progress = min(1.0, Double(totalBytes) / Double(expectedLength))
                    if progress - lastReportedProgress >= 0.02 {
                        lastReportedProgress = progress
                        onProgress(progress)
                    }
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        try handle.close()
        onProgress(1.0)
    }

    // MARK: - Parsing & Crypto Helpers

    private struct GitHubReleaseDTO: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }

        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]
    }

    nonisolated static func decodeRelease(from data: Data) throws -> ReleaseInfo {
        let dto: GitHubReleaseDTO
        do {
            dto = try JSONDecoder().decode(GitHubReleaseDTO.self, from: data)
        } catch {
            throw UpdateError.invalidReleasePayload
        }

        guard dto.draft != true, dto.prerelease != true else {
            throw UpdateError.invalidReleasePayload
        }
        guard let version = SemVer(parsing: dto.tag_name),
              let htmlURL = URL(string: dto.html_url),
              isAllowedURL(htmlURL) else {
            throw UpdateError.invalidReleasePayload
        }

        guard let dmgAsset = dto.assets.first(where: {
            $0.name.hasPrefix("Dynamic-Pill-") && $0.name.hasSuffix("-arm64.dmg")
        }),
              let dmgURL = URL(string: dmgAsset.browser_download_url),
              isAllowedURL(dmgURL) else {
            throw UpdateError.noCompatibleAsset
        }

        let expectedSHAName = "\(dmgAsset.name).sha256"
        let shaURL: URL? = dto.assets.first(where: { $0.name == expectedSHAName }).flatMap { asset in
            guard let url = URL(string: asset.browser_download_url), isAllowedURL(url) else { return nil }
            return url
        }

        return ReleaseInfo(
            version: version,
            tagName: dto.tag_name,
            title: (dto.name?.isEmpty == false ? dto.name! : dto.tag_name),
            releaseNotes: dto.body ?? "",
            htmlURL: htmlURL,
            dmgURL: dmgURL,
            dmgFileName: dmgAsset.name,
            sha256URL: shaURL
        )
    }

    nonisolated static func parseSHA256(_ content: String, expectedFileName: String) -> String? {
        let lines = content.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let firstLine = lines.first else { return nil }

        // Split into hash token + optional filename remainder.
        let parts = firstLine.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
        guard let hashToken = parts.first else { return nil }

        let hash = String(hashToken).lowercased()
        guard hash.count == 64,
              hash.allSatisfy({ ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }) else {
            return nil
        }

        if parts.count == 2 {
            var fileToken = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            if fileToken.hasPrefix("*") {
                fileToken.removeFirst()
            }
            guard fileToken == expectedFileName else { return nil }
        }

        return hash
    }

    nonisolated static func computeSHA256(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 65_536)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func parseMountPoint(fromPlistData data: Data) -> URL? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]] else {
            return nil
        }
        for entity in entities {
            if let path = entity["mount-point"] as? String, !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return nil
    }
}

// MARK: - Redirect Guard

private final class RedirectGuardDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var _rejectedURL: URL?

    var rejectedURL: URL? {
        lock.lock()
        defer { lock.unlock() }
        return _rejectedURL
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if UpdateManager.isAllowedURL(request.url) {
            completionHandler(request)
        } else {
            lock.lock()
            _rejectedURL = request.url
            lock.unlock()
            task.cancel()
            completionHandler(nil)
        }
    }
}

// MARK: - Self-Contained Async Process Helper

private struct ProcessOutput: Sendable {
    let exitCode: Int32
    let stdout: Data
    let stderr: Data

    var stderrSummary: String {
        let text = String(data: stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? "exit code \(exitCode)" : text
    }
}

private enum ProcessHelper {
    private static let maxOutputBytes = 1_048_576

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var finished = false
        var stdoutData = Data()
        var stderrData = Data()
        var timeoutItem: DispatchWorkItem?
    }

    static func run(executable: String, arguments: [String], timeout: TimeInterval) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let state = State()
            let group = DispatchGroup()

            func drain(_ handle: FileHandle, into assign: @escaping @Sendable (Data) -> Void) {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    defer { group.leave() }
                    var collected = Data()
                    while true {
                        let chunk = handle.availableData
                        if chunk.isEmpty { break }
                        if collected.count < maxOutputBytes {
                            let remaining = maxOutputBytes - collected.count
                            collected.append(chunk.prefix(remaining))
                        }
                    }
                    assign(collected)
                }
            }

            drain(stdoutPipe.fileHandleForReading) { data in
                state.lock.lock()
                state.stdoutData = data
                state.lock.unlock()
            }
            drain(stderrPipe.fileHandleForReading) { data in
                state.lock.lock()
                state.stderrData = data
                state.lock.unlock()
            }

            let timeoutWork = DispatchWorkItem {
                state.lock.lock()
                let alreadyFinished = state.finished
                state.lock.unlock()
                if !alreadyFinished && process.isRunning {
                    process.terminate()
                }
            }
            state.lock.lock()
            state.timeoutItem = timeoutWork
            state.lock.unlock()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutWork)

            process.terminationHandler = { proc in
                state.lock.lock()
                state.timeoutItem?.cancel()
                state.timeoutItem = nil
                state.lock.unlock()

                group.notify(queue: DispatchQueue.global(qos: .utility)) {
                    state.lock.lock()
                    defer { state.lock.unlock() }
                    guard !state.finished else { return }
                    state.finished = true
                    continuation.resume(returning: ProcessOutput(
                        exitCode: proc.terminationStatus,
                        stdout: state.stdoutData,
                        stderr: state.stderrData
                    ))
                }
            }

            do {
                try process.run()
            } catch {
                state.lock.lock()
                state.timeoutItem?.cancel()
                state.timeoutItem = nil
                let shouldResume = !state.finished
                state.finished = true
                state.lock.unlock()
                if shouldResume {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
