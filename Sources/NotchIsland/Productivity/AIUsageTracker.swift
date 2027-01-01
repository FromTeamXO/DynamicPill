import Darwin
import Foundation

enum AIProviderID: String, CaseIterable, Identifiable, Sendable {
    case claudeCode
    case codex
    case cursor
    case copilot

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .copilot: "GitHub Copilot"
        }
    }

    var symbol: String {
        switch self {
        case .claudeCode: "sparkles"
        case .codex: "terminal.fill"
        case .cursor: "cursorarrow.rays"
        case .copilot: "chevron.left.forwardslash.chevron.right"
        }
    }
}

enum AIUsageStatus: Equatable, Sendable {
    case observedLocal(
        inputTokens: Int,
        outputTokens: Int,
        cacheReadTokens: Int,
        sessions: Int,
        estimatedCostUSD: Double?
    )
    case detectedNoLogs
    case notDetected
}

struct AIProviderUsage: Identifiable, Equatable, Sendable {
    var id: AIProviderID
    var status: AIUsageStatus
    var detailNote: String
    var lastScannedAt: Date?

    var totalObservedTokens: Int {
        switch status {
        case .observedLocal(let input, let output, let cacheRead, _, _):
            return input + output + cacheRead
        case .detectedNoLogs, .notDetected:
            return 0
        }
    }
}

/// Local-only, honest AI usage scanner.
/// Zero network requests, zero API keys, zero invented quotas, zero background polling.
@MainActor
final class AIUsageTracker: ObservableObject {
    nonisolated static let maxFilesPerProvider = 40
    nonisolated static let maxBytesPerFile = 2 * 1024 * 1024

    @Published private(set) var providers: [AIProviderUsage]
    @Published private(set) var isRefreshing: Bool = false
    @Published private(set) var lastRefreshedAt: Date?

    private let homeDirectory: URL

    init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
        self.providers = AIProviderID.allCases.map { id in
            AIProviderUsage(
                id: id,
                status: .notDetected,
                detailNote: "Tap Refresh to scan local logs",
                lastScannedAt: nil
            )
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let home = homeDirectory
        let scanDate = Date()

        let results = await Task.detached(priority: .utility) {
            Self.scanAllProviders(homeDirectory: home, scanDate: scanDate)
        }.value

        providers = results
        lastRefreshedAt = scanDate
        isRefreshing = false
    }

    // MARK: - Pure Bounded Parsers

    /// Scans Claude Code JSONL lines for `message.usage.{input_tokens, output_tokens, cache_read_input_tokens}`.
    /// Tolerates malformed or partial lines without throwing.
    nonisolated static func parseClaudeJSONL(_ data: Data) -> (input: Int, output: Int, cacheRead: Int) {
        var totalInput = 0
        var totalOutput = 0
        var totalCacheRead = 0

        for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  let message = obj["message"] as? [String: Any],
                  let usage = message["usage"] as? [String: Any] else {
                continue
            }
            totalInput += nonNegativeInt(usage["input_tokens"])
            totalOutput += nonNegativeInt(usage["output_tokens"])
            totalCacheRead += nonNegativeInt(usage["cache_read_input_tokens"])
        }

        return (totalInput, totalOutput, totalCacheRead)
    }

    /// Scans Codex JSONL lines for `token_count` / `usage` objects extracting
    /// `input_tokens`, `output_tokens`, and `cached_input_tokens`.
    /// Tracks `total_token_usage` snapshots as max-per-file to avoid double counting cumulative events.
    nonisolated static func parseCodexJSONL(_ data: Data) -> (input: Int, output: Int, cacheRead: Int) {
        var incrementalInput = 0
        var incrementalOutput = 0
        var incrementalCacheRead = 0

        var cumulativeInput = 0
        var cumulativeOutput = 0
        var cumulativeCacheRead = 0

        for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            guard let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else {
                continue
            }

            if let usage = obj["usage"] as? [String: Any] {
                incrementalInput += nonNegativeInt(usage["input_tokens"])
                incrementalOutput += nonNegativeInt(usage["output_tokens"])
                incrementalCacheRead += nonNegativeInt(usage["cached_input_tokens"])
                continue
            }

            let container = (obj["payload"] as? [String: Any]) ?? obj
            if let usage = container["usage"] as? [String: Any] {
                incrementalInput += nonNegativeInt(usage["input_tokens"])
                incrementalOutput += nonNegativeInt(usage["output_tokens"])
                incrementalCacheRead += nonNegativeInt(usage["cached_input_tokens"])
                continue
            }

            if let tokenCount = obj["token_count"] as? [String: Any] {
                if let lastUsage = tokenCount["last_token_usage"] as? [String: Any] {
                    incrementalInput += nonNegativeInt(lastUsage["input_tokens"])
                    incrementalOutput += nonNegativeInt(lastUsage["output_tokens"])
                    incrementalCacheRead += nonNegativeInt(lastUsage["cached_input_tokens"])
                } else if let totalUsage = tokenCount["total_token_usage"] as? [String: Any] {
                    cumulativeInput = max(cumulativeInput, nonNegativeInt(totalUsage["input_tokens"]))
                    cumulativeOutput = max(cumulativeOutput, nonNegativeInt(totalUsage["output_tokens"]))
                    cumulativeCacheRead = max(cumulativeCacheRead, nonNegativeInt(totalUsage["cached_input_tokens"]))
                } else {
                    incrementalInput += nonNegativeInt(tokenCount["input_tokens"])
                    incrementalOutput += nonNegativeInt(tokenCount["output_tokens"])
                    incrementalCacheRead += nonNegativeInt(tokenCount["cached_input_tokens"])
                }
                continue
            }

            if let info = container["info"] as? [String: Any] {
                if let lastUsage = info["last_token_usage"] as? [String: Any] {
                    incrementalInput += nonNegativeInt(lastUsage["input_tokens"])
                    incrementalOutput += nonNegativeInt(lastUsage["output_tokens"])
                    incrementalCacheRead += nonNegativeInt(lastUsage["cached_input_tokens"])
                } else if let totalUsage = info["total_token_usage"] as? [String: Any] {
                    cumulativeInput = max(cumulativeInput, nonNegativeInt(totalUsage["input_tokens"]))
                    cumulativeOutput = max(cumulativeOutput, nonNegativeInt(totalUsage["output_tokens"]))
                    cumulativeCacheRead = max(cumulativeCacheRead, nonNegativeInt(totalUsage["cached_input_tokens"]))
                }
                continue
            }

            if (container["type"] as? String) == "token_count" {
                incrementalInput += nonNegativeInt(container["input_tokens"])
                incrementalOutput += nonNegativeInt(container["output_tokens"])
                incrementalCacheRead += nonNegativeInt(container["cached_input_tokens"])
            }
        }

        return (
            incrementalInput + cumulativeInput,
            incrementalOutput + cumulativeOutput,
            incrementalCacheRead + cumulativeCacheRead
        )
    }

    /// Rough baseline cost estimate (Sonnet-class rates: $3/M input, $15/M output, $0.30/M cache read).
    /// Always surfaced with an explicit "est. cost only, quota unavailable" note.
    nonisolated static func estimateClaudeCostUSD(input: Int, output: Int, cacheRead: Int) -> Double {
        let i = Double(max(0, input)) * 3.0 / 1_000_000.0
        let o = Double(max(0, output)) * 15.0 / 1_000_000.0
        let c = Double(max(0, cacheRead)) * 0.30 / 1_000_000.0
        return i + o + c
    }

    // MARK: - Bounded Local Filesystem Scanning

    nonisolated private static func scanAllProviders(homeDirectory: URL, scanDate: Date) -> [AIProviderUsage] {
        [
            scanClaude(homeDirectory: homeDirectory, scanDate: scanDate),
            scanCodex(homeDirectory: homeDirectory, scanDate: scanDate),
            scanCursor(homeDirectory: homeDirectory, scanDate: scanDate),
            scanCopilot(homeDirectory: homeDirectory, scanDate: scanDate)
        ]
    }

    nonisolated private static func scanClaude(homeDirectory: URL, scanDate: Date) -> AIProviderUsage {
        let claudeRoot = homeDirectory.appendingPathComponent(".claude", isDirectory: true)
        let projectsDir = claudeRoot.appendingPathComponent("projects", isDirectory: true)
        let files = newestJSONLFiles(in: projectsDir, limit: maxFilesPerProvider)

        guard !files.isEmpty else {
            let detected = isRegularDirectoryOrFile(at: claudeRoot)
            return AIProviderUsage(
                id: .claudeCode,
                status: detected ? .detectedNoLogs : .notDetected,
                detailNote: detected ? "Detected · no local token logs found" : "Not detected locally",
                lastScannedAt: scanDate
            )
        }

        var totalInput = 0
        var totalOutput = 0
        var totalCacheRead = 0
        var parsedSessions = 0

        for url in files {
            guard let data = readTailRegularFile(at: url, maxBytes: maxBytesPerFile) else { continue }
            let counts = parseClaudeJSONL(data)
            totalInput += counts.input
            totalOutput += counts.output
            totalCacheRead += counts.cacheRead
            if counts.input > 0 || counts.output > 0 || counts.cacheRead > 0 {
                parsedSessions += 1
            }
        }

        if parsedSessions == 0 && totalInput == 0 && totalOutput == 0 && totalCacheRead == 0 {
            return AIProviderUsage(
                id: .claudeCode,
                status: .detectedNoLogs,
                detailNote: "Detected · no token usage entries in local logs",
                lastScannedAt: scanDate
            )
        }

        let estimated = estimateClaudeCostUSD(input: totalInput, output: totalOutput, cacheRead: totalCacheRead)
        return AIProviderUsage(
            id: .claudeCode,
            status: .observedLocal(
                inputTokens: totalInput,
                outputTokens: totalOutput,
                cacheReadTokens: totalCacheRead,
                sessions: parsedSessions,
                estimatedCostUSD: estimated
            ),
            detailNote: "Observed local logs · est. cost only, quota unavailable",
            lastScannedAt: scanDate
        )
    }

    nonisolated private static func scanCodex(homeDirectory: URL, scanDate: Date) -> AIProviderUsage {
        let codexRoot = homeDirectory.appendingPathComponent(".codex", isDirectory: true)
        let sessionsDir = codexRoot.appendingPathComponent("sessions", isDirectory: true)
        var files = newestJSONLFiles(in: sessionsDir, limit: maxFilesPerProvider)
        if files.isEmpty {
            files = newestJSONLFiles(in: codexRoot, limit: maxFilesPerProvider)
        }

        guard !files.isEmpty else {
            let detected = isRegularDirectoryOrFile(at: codexRoot)
            return AIProviderUsage(
                id: .codex,
                status: detected ? .detectedNoLogs : .notDetected,
                detailNote: detected ? "Detected · no local token logs found" : "Not detected locally",
                lastScannedAt: scanDate
            )
        }

        var totalInput = 0
        var totalOutput = 0
        var totalCacheRead = 0
        var parsedSessions = 0

        for url in files {
            guard let data = readTailRegularFile(at: url, maxBytes: maxBytesPerFile) else { continue }
            let counts = parseCodexJSONL(data)
            totalInput += counts.input
            totalOutput += counts.output
            totalCacheRead += counts.cacheRead
            if counts.input > 0 || counts.output > 0 || counts.cacheRead > 0 {
                parsedSessions += 1
            }
        }

        if parsedSessions == 0 && totalInput == 0 && totalOutput == 0 && totalCacheRead == 0 {
            return AIProviderUsage(
                id: .codex,
                status: .detectedNoLogs,
                detailNote: "Detected · no token usage entries in local logs",
                lastScannedAt: scanDate
            )
        }

        return AIProviderUsage(
            id: .codex,
            status: .observedLocal(
                inputTokens: totalInput,
                outputTokens: totalOutput,
                cacheReadTokens: totalCacheRead,
                sessions: parsedSessions,
                estimatedCostUSD: nil
            ),
            detailNote: "Observed local logs · quota unavailable",
            lastScannedAt: scanDate
        )
    }

    nonisolated private static func scanCursor(homeDirectory: URL, scanDate: Date) -> AIProviderUsage {
        let cursorDir = homeDirectory.appendingPathComponent(".cursor", isDirectory: true)
        let cursorApp = URL(fileURLWithPath: "/Applications/Cursor.app", isDirectory: true)
        let detected = isRegularDirectoryOrFile(at: cursorDir) || FileManager.default.fileExists(atPath: cursorApp.path)
        return AIProviderUsage(
            id: .cursor,
            status: detected ? .detectedNoLogs : .notDetected,
            detailNote: detected ? "Installed · local token logs unavailable" : "Not detected locally",
            lastScannedAt: scanDate
        )
    }

    nonisolated private static func scanCopilot(homeDirectory: URL, scanDate: Date) -> AIProviderUsage {
        let copilotConfig = homeDirectory.appendingPathComponent(".config/github-copilot", isDirectory: true)
        let vscodeExtensions = homeDirectory.appendingPathComponent(".vscode/extensions", isDirectory: true)
        var detected = isRegularDirectoryOrFile(at: copilotConfig)

        if !detected, let entries = try? FileManager.default.contentsOfDirectory(atPath: vscodeExtensions.path) {
            detected = entries.contains { $0.lowercased().hasPrefix("github.copilot") }
        }

        return AIProviderUsage(
            id: .copilot,
            status: detected ? .detectedNoLogs : .notDetected,
            detailNote: detected ? "Installed · local token logs unavailable" : "Not detected locally",
            lastScannedAt: scanDate
        )
    }

    nonisolated private static func newestJSONLFiles(in directory: URL, limit: Int) -> [URL] {
        guard limit > 0, isRegularDirectoryOrFile(at: directory) else { return [] }
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .contentModificationDateKey]

        // Manual stack avoids following symlinked subdirectories.
        var stack: [URL] = [directory]
        var candidates: [(url: URL, modified: Date)] = []

        while let current = stack.popLast() {
            guard let children = try? fm.contentsOfDirectory(at: current, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
                continue
            }
            for child in children {
                guard let values = try? child.resourceValues(forKeys: Set(keys)),
                      values.isSymbolicLink != true else {
                    continue
                }
                if values.isDirectory == true {
                    stack.append(child)
                } else if values.isRegularFile == true && child.pathExtension.lowercased() == "jsonl" {
                    candidates.append((child, values.contentModificationDate ?? .distantPast))
                }
            }
        }

        return candidates
            .sorted { $0.modified > $1.modified }
            .prefix(limit)
            .map(\.url)
    }

    /// Reads up to the newest `maxBytes` of a regular file without following symlinks.
    /// If truncated from the front, drops the partial leading line so JSONL parsing stays clean.
    nonisolated private static func readTailRegularFile(at url: URL, maxBytes: Int) -> Data? {
        guard maxBytes > 0 else { return nil }
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var info = stat()
        guard Darwin.fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }

        let fileSize = max(0, Int64(info.st_size))
        guard fileSize > 0 else { return Data() }

        let limit = Int64(maxBytes)
        let truncated = fileSize > limit
        let bytesToRead = Int(truncated ? limit : fileSize)
        if truncated {
            let offset = fileSize - limit
            guard Darwin.lseek(fd, offset, SEEK_SET) == offset else { return nil }
        }

        var buffer = [UInt8](repeating: 0, count: bytesToRead)
        var totalRead = 0
        while totalRead < bytesToRead {
            let chunk = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(fd, base.advanced(by: totalRead), bytesToRead - totalRead)
            }
            if chunk > 0 {
                totalRead += chunk
            } else if chunk == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }

        var data = Data(buffer.prefix(totalRead))
        if truncated, let firstNewline = data.firstIndex(of: 0x0A) {
            data = data.subdata(in: data.index(after: firstNewline)..<data.endIndex)
        }
        return data
    }

    nonisolated private static func isRegularDirectoryOrFile(at url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]) else { return false }
        guard values.isSymbolicLink != true else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    nonisolated private static func nonNegativeInt(_ value: Any?) -> Int {
        guard let value else { return 0 }
        if let number = value as? NSNumber {
            // Reject JSON booleans bridged to NSNumber.
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return 0 }
            let raw = number.doubleValue
            guard raw.isFinite, raw > 0 else { return 0 }
            return Int(min(raw, Double(Int.max / 4)))
        }
        return 0
    }
}
