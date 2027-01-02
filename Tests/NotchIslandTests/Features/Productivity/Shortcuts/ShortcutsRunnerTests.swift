import Foundation
import Testing
@testable import NotchIsland

private actor ShortcutCommandLog {
    private(set) var calls: [[String]] = []
    private var nextResult: Result<ProcessRunner.Output, Error>

    init(
        defaultOutput: ProcessRunner.Output = ProcessRunner.Output(
            exitCode: 0,
            terminationReason: .exit,
            stdout: Data(),
            stderr: Data()
        )
    ) {
        self.nextResult = .success(defaultOutput)
    }

    func setNextOutput(_ output: ProcessRunner.Output) {
        nextResult = .success(output)
    }

    func recordAndReturn(_ args: [String]) throws -> ProcessRunner.Output {
        calls.append(args)
        return try nextResult.get()
    }

    func recordedCalls() -> [[String]] {
        calls
    }
}

@Suite("Wave 1 — ShortcutsRunner")
@MainActor
struct ShortcutsRunnerTests {
    @Test("parseShortcutList trims, drops blanks, preserves order, and deduplicates case-sensitively")
    func parseListBehavior() {
        let raw = "  Build App \n\nDeploy\nBuild App\nbuild app\n  \r\nFocus Mode  \n"
        #expect(ShortcutsRunner.parseShortcutList(raw) == ["Build App", "Deploy", "build app", "Focus Mode"])
    }

    @Test("refresh, validation, and argument-array safety with injected executor")
    func refreshRunAndSafety() async {
        let (suiteName, defaults) = makeTestDefaults("shortcuts")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let dangerousName = "Test; echo pwn"
        let log = ShortcutCommandLog(
            defaultOutput: ProcessRunner.Output(
                exitCode: 0,
                terminationReason: .exit,
                stdout: Data("Morning Brief\n\(dangerousName)\n".utf8),
                stderr: Data()
            )
        )
        let runner = ShortcutsRunner(defaults: defaults) { args, _ in
            try await log.recordAndReturn(args)
        }

        // Rejects empty and unknown shortcuts before invoking executor.
        #expect(await runner.run("") == false)
        #expect(await runner.run("Unknown") == false)
        #expect(await log.recordedCalls().isEmpty)

        await runner.refresh()
        #expect(runner.availableShortcuts == ["Morning Brief", dangerousName])

        await log.setNextOutput(
            ProcessRunner.Output(exitCode: 0, terminationReason: .exit, stdout: Data(), stderr: Data())
        )
        #expect(await runner.run(dangerousName) == true)

        let calls = await log.recordedCalls()
        #expect(calls == [["list"], ["run", dangerousName]])
    }

    @Test("togglePin and movePinned persist in isolated UserDefaults")
    func pinPersistence() {
        let (suiteName, defaults) = makeTestDefaults("shortcuts-pins")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let log = ShortcutCommandLog()
        let runner = ShortcutsRunner(defaults: defaults) { args, _ in
            try await log.recordAndReturn(args)
        }

        runner.togglePin("One")
        runner.togglePin("Two")
        runner.togglePin("Three")
        #expect(runner.isPinned("Two") == true)
        runner.movePinned(from: 2, to: 0)
        #expect(runner.pinnedShortcuts == ["Three", "One", "Two"])

        let reloaded = ShortcutsRunner(defaults: defaults) { args, _ in
            try await log.recordAndReturn(args)
        }
        #expect(reloaded.pinnedShortcuts == ["Three", "One", "Two"])

        reloaded.togglePin("One")
        #expect(reloaded.isPinned("One") == false)
        #expect(reloaded.pinnedShortcuts == ["Three", "Two"])
    }
}
