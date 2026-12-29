import Foundation
import Testing
@testable import NotchIsland

struct ProcessRunnerTests {
    @Test func drainsLargeStderrAndStdoutConcurrentlyWithoutDeadlock() throws {
        // Exceed the 64 KB macOS pipe buffer on stderr before writing to stdout.
        let stderrBytes = 256 * 1024
        let stdoutBytes = 128 * 1024
        let script = """
        import sys
        sys.stderr.buffer.write(b'E' * \(stderrBytes))
        sys.stderr.buffer.flush()
        sys.stdout.buffer.write(b'O' * \(stdoutBytes))
        sys.stdout.buffer.flush()
        """
        let output = try ProcessRunner.run(
            "/usr/bin/python3",
            arguments: ["-c", script],
            timeout: 5,
            maxOutputBytes: 1 * 1024 * 1024
        )
        #expect(output.exitCode == 0)
        #expect(output.terminationReason == .exit)
        #expect(output.stderr.count == stderrBytes)
        #expect(output.stdout.count == stdoutBytes)
        #expect(output.stderr.allSatisfy { $0 == UInt8(ascii: "E") })
        #expect(output.stdout.allSatisfy { $0 == UInt8(ascii: "O") })
    }

    @Test func timeoutTerminatesSleepProcess() {
        let start = Date()
        do {
            _ = try ProcessRunner.run("/bin/sleep", arguments: ["30"], timeout: 0.25)
            Issue.record("Expected ProcessRunnerError.timedOut")
        } catch let error as ProcessRunnerError {
            #expect(error == .timedOut(timeout: 0.25))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 3.0)
    }

    @Test func timeoutEscalatesToSigkillWhenSigtermIgnored() throws {
        let pidFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchisland-sigkill-\(UUID().uuidString).pid")
        defer { try? FileManager.default.removeItem(at: pidFile) }
        let start = Date()
        do {
            _ = try ProcessRunner.run(
                "/bin/sh",
                arguments: ["-c", "echo $$ > '\(pidFile.path)'; trap '' TERM; while true; do sleep 1; done"],
                timeout: 0.25,
                killGracePeriod: 0.15
            )
            Issue.record("Expected ProcessRunnerError.timedOut")
        } catch let error as ProcessRunnerError {
            #expect(error == .timedOut(timeout: 0.25))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        let elapsed = Date().timeIntervalSince(start)
        // Must return promptly via SIGKILL rather than falling back to forceFinishWorkItem (~1.4s).
        #expect(elapsed < 1.0)
        if let pidText = try? String(contentsOf: pidFile, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           let childPID = pid_t(pidText) {
            let killResult = Darwin.kill(childPID, 0)
            #expect(killResult == -1 && errno == ESRCH)
        } else {
            Issue.record("Expected trap-TERM child to record its PID")
        }
    }

    @Test func outputByteCapFailsCleanly() {
        let start = Date()
        do {
            _ = try ProcessRunner.run(
                "/bin/dd",
                arguments: ["if=/dev/zero", "bs=65536", "count=1"],
                timeout: 5,
                maxOutputBytes: 4096
            )
            Issue.record("Expected ProcessRunnerError.outputLimitExceeded")
        } catch let error as ProcessRunnerError {
            #expect(error == .outputLimitExceeded(maxBytes: 4096))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(Date().timeIntervalSince(start) < 3.0)
    }

    @Test func outputByteCapStopsInfiniteOutputStream() {
        let start = Date()
        do {
            _ = try ProcessRunner.run(
                "/usr/bin/yes",
                arguments: ["overflow"],
                timeout: 5,
                maxOutputBytes: 8192
            )
            Issue.record("Expected ProcessRunnerError.outputLimitExceeded")
        } catch let error as ProcessRunnerError {
            #expect(error == .outputLimitExceeded(maxBytes: 8192))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(Date().timeIntervalSince(start) < 3.0)
    }

    @Test func returnsNonZeroExitCodeAndStderr() throws {
        let output = try ProcessRunner.run(
            "/bin/sh",
            arguments: ["-c", "echo out; echo err >&2; exit 42"],
            timeout: 5
        )
        #expect(output.exitCode == 42)
        #expect(output.terminationReason == .exit)
        #expect(String(decoding: output.stdout, as: UTF8.self) == "out\n")
        #expect(String(decoding: output.stderr, as: UTF8.self) == "err\n")
    }

    @Test func missingExecutableThrowsLaunchFailed() {
        let missingPath = "/nonexistent/notchisland-missing-binary-\(UUID().uuidString)"
        do {
            _ = try ProcessRunner.run(missingPath, timeout: 2)
            Issue.record("Expected ProcessRunnerError.launchFailed")
        } catch let error as ProcessRunnerError {
            if case let .launchFailed(executable, _) = error {
                #expect(executable == missingPath)
            } else {
                Issue.record("Unexpected ProcessRunnerError: \(error)")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func doesNotHangWhenGrandchildInheritsPipes() throws {
        let start = Date()
        let output = try ProcessRunner.run(
            "/bin/sh",
            arguments: ["-c", "echo done; (sleep 2) &"],
            timeout: 5
        )
        #expect(output.exitCode == 0)
        #expect(String(decoding: output.stdout, as: UTF8.self) == "done\n")
        #expect(Date().timeIntervalSince(start) < 1.5)
    }

    @Test func rejectsNonFiniteTimeouts() async {
        for invalid in [TimeInterval.infinity, -TimeInterval.infinity, 0, -1] {
            do {
                _ = try ProcessRunner.run("/bin/echo", arguments: ["hi"], timeout: invalid)
                Issue.record("Expected ProcessRunnerError.timedOut for \(invalid)")
            } catch let error as ProcessRunnerError {
                #expect(error == .timedOut(timeout: invalid))
            } catch {
                Issue.record("Unexpected error for \(invalid): \(error)")
            }
            do {
                _ = try await ProcessRunner.runAsync("/bin/echo", arguments: ["hi"], timeout: invalid)
                Issue.record("Expected async ProcessRunnerError.timedOut for \(invalid)")
            } catch let error as ProcessRunnerError {
                #expect(error == .timedOut(timeout: invalid))
            } catch {
                Issue.record("Unexpected async error for \(invalid): \(error)")
            }
        }

        do {
            _ = try ProcessRunner.run("/bin/echo", arguments: ["hi"], timeout: .nan)
            Issue.record("Expected ProcessRunnerError.timedOut for NaN")
        } catch let error as ProcessRunnerError {
            if case let .timedOut(timeout) = error {
                #expect(timeout.isNaN)
            } else {
                Issue.record("Unexpected ProcessRunnerError for NaN: \(error)")
            }
        } catch {
            Issue.record("Unexpected error for NaN: \(error)")
        }

        do {
            _ = try await ProcessRunner.runAsync("/bin/echo", arguments: ["hi"], timeout: .nan)
            Issue.record("Expected async ProcessRunnerError.timedOut for NaN")
        } catch let error as ProcessRunnerError {
            if case let .timedOut(timeout) = error {
                #expect(timeout.isNaN)
            } else {
                Issue.record("Unexpected async ProcessRunnerError for NaN: \(error)")
            }
        } catch {
            Issue.record("Unexpected async error for NaN: \(error)")
        }
    }

    @Test func runAsyncExecutesConcurrentlyWithoutBlockingCooperativePool() async throws {
        let count = max(12, ProcessInfo.processInfo.activeProcessorCount * 2)
        let barrierDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchisland-concurrency-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: barrierDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: barrierDirectory) }

        // Every child must reach the barrier before any child can finish. A runner
        // that blocks the cooperative pool cannot start all children and times out.
        // The timeout is only a hang guard, not a process-startup benchmark.
        let script = """
        directory=$1
        count=$2
        index=$3
        /usr/bin/touch "$directory/$index" || exit 1
        while :; do
            set -- "$directory"/*
            [ "$#" -ge "$count" ] && break
            /bin/sleep 0.05
        done
        printf 'task-%s' "$index"
        """

        let results = try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for i in 0..<count {
                group.addTask {
                    let output = try await ProcessRunner.runAsync(
                        "/bin/sh",
                        arguments: ["-c", script, "barrier", barrierDirectory.path, String(count), String(i)],
                        timeout: 15
                    )
                    #expect(output.exitCode == 0)
                    return (i, String(decoding: output.stdout, as: UTF8.self))
                }
            }
            var collected: [Int: String] = [:]
            for try await (index, text) in group {
                collected[index] = text
            }
            return collected
        }

        #expect(results.count == count)
        for i in 0..<count {
            #expect(results[i] == "task-\(i)")
        }
    }

    @Test func runAsyncDoesNotHangWhenGrandchildInheritsPipes() async throws {
        let start = Date()
        let output = try await ProcessRunner.runAsync(
            "/bin/sh",
            arguments: ["-c", "echo async-done; (sleep 2) &"],
            timeout: 5
        )
        #expect(output.exitCode == 0)
        #expect(String(decoding: output.stdout, as: UTF8.self) == "async-done\n")
        #expect(Date().timeIntervalSince(start) < 1.5)
    }
}
