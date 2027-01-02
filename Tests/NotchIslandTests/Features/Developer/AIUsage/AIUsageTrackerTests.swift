import Foundation
import Testing
@testable import NotchIsland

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
        let home = try makeTempDirectory(prefix: "ai-usage-home")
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
        let home = try makeTempDirectory(prefix: "ai-usage-custom")
        defer { try? FileManager.default.removeItem(at: home) }
        let (suiteName, defaults) = makeTestDefaults("ai-usage-custom")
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
