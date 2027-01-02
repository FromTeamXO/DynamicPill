import Combine
import Foundation

/// On-demand runner for Apple Shortcuts (`/usr/bin/shortcuts`).
/// Performs zero startup polling and passes arguments directly to `ProcessRunner` (no shell interpolation).
@MainActor
final class ShortcutsRunner: ObservableObject {
    typealias CommandExecutor = @Sendable ([String], TimeInterval) async throws -> ProcessRunner.Output

    static let executablePath = "/usr/bin/shortcuts"
    static let pinnedDefaultsKey = "shortcuts.pinned"
    static let listTimeout: TimeInterval = 5
    static let runTimeout: TimeInterval = 30

    @Published private(set) var availableShortcuts: [String] = []
    @Published private(set) var pinnedShortcuts: [String] = []
    @Published private(set) var isRefreshing: Bool = false
    @Published private(set) var runningShortcut: String?
    @Published private(set) var lastError: String?

    /// Receives `(message, isError)` after a run attempt completes so the host can display a brief notice.
    var onStatus: ((String, Bool) -> Void)?

    private let defaults: UserDefaults?
    private let executor: CommandExecutor

    init(
        defaults: UserDefaults? = .standard,
        executor: @escaping CommandExecutor = ShortcutsRunner.defaultExecutor
    ) {
        self.defaults = defaults
        self.executor = executor
        let saved = defaults?.stringArray(forKey: Self.pinnedDefaultsKey) ?? []
        self.pinnedShortcuts = Self.deduplicated(saved)
    }

    static func defaultExecutor(arguments: [String], timeout: TimeInterval) async throws -> ProcessRunner.Output {
        try await ProcessRunner.runAsync(executablePath, arguments: arguments, timeout: timeout)
    }

    /// Splits raw `/usr/bin/shortcuts list` output into trimmed, non-empty, order-preserving,
    /// case-sensitively deduplicated shortcut names.
    static func parseShortcutList(_ raw: String) -> [String] {
        let lines = raw.components(separatedBy: .newlines)
        return deduplicated(lines)
    }

    private static func deduplicated(_ rawNames: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        result.reserveCapacity(rawNames.count)
        for rawName in rawNames {
            let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let output = try await executor(["list"], Self.listTimeout)
            if output.exitCode == 0 {
                let raw = String(decoding: output.stdout, as: UTF8.self)
                availableShortcuts = Self.parseShortcutList(raw)
                lastError = nil
            } else {
                lastError = Self.extractErrorMessage(
                    from: output,
                    fallback: "Failed to list Shortcuts (exit \(output.exitCode))."
                )
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    @discardableResult
    func run(_ name: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            let message = "Shortcut name cannot be empty."
            lastError = message
            onStatus?(message, true)
            return false
        }
        guard availableShortcuts.contains(name) else {
            let message = "Shortcut \"\(trimmed)\" is unavailable. Refresh Shortcuts first."
            lastError = message
            onStatus?(message, true)
            return false
        }
        guard runningShortcut == nil else {
            if let current = runningShortcut {
                onStatus?("Already running \"\(current)\".", true)
            }
            return false
        }

        runningShortcut = name
        defer { runningShortcut = nil }
        lastError = nil

        do {
            let output = try await executor(["run", name], Self.runTimeout)
            if output.exitCode == 0 {
                onStatus?("Ran \"\(name)\"", false)
                return true
            } else {
                let message = Self.extractErrorMessage(
                    from: output,
                    fallback: "Shortcut \"\(name)\" failed (exit \(output.exitCode))."
                )
                lastError = message
                onStatus?(message, true)
                return false
            }
        } catch {
            let message = error.localizedDescription
            lastError = message
            onStatus?(message, true)
            return false
        }
    }

    func togglePin(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if pinnedShortcuts.contains(trimmed) {
            pinnedShortcuts.removeAll { $0 == trimmed }
        } else {
            pinnedShortcuts.append(trimmed)
        }
        persistPinned()
    }

    func isPinned(_ name: String) -> Bool {
        pinnedShortcuts.contains(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Reorders the pinned list by removing the item at `from` and inserting it at index `to`.
    func movePinned(from: Int, to: Int) {
        guard pinnedShortcuts.indices.contains(from),
              pinnedShortcuts.indices.contains(to),
              from != to else { return }
        let item = pinnedShortcuts.remove(at: from)
        pinnedShortcuts.insert(item, at: to)
        persistPinned()
    }

    private func persistPinned() {
        defaults?.set(pinnedShortcuts, forKey: Self.pinnedDefaultsKey)
    }

    private static func extractErrorMessage(from output: ProcessRunner.Output, fallback: String) -> String {
        let stderr = String(decoding: output.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !stderr.isEmpty {
            return String(stderr.prefix(180))
        }
        let stdout = String(decoding: output.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if !stdout.isEmpty {
            return String(stdout.prefix(180))
        }
        return fallback
    }
}
