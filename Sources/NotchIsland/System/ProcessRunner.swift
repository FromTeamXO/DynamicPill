import Foundation

enum ProcessRunnerError: Error, Sendable, Equatable, LocalizedError {
    case launchFailed(executable: String, reason: String)
    case pipeCreationFailed(errno: Int32)
    case timedOut(timeout: TimeInterval)
    case outputLimitExceeded(maxBytes: Int)

    var errorDescription: String? {
        switch self {
        case let .launchFailed(executable, reason):
            return "Failed to launch \(executable): \(reason)"
        case let .pipeCreationFailed(errno):
            return "Failed to create pipe (errno \(errno))."
        case let .timedOut(timeout):
            return "Process timed out after \(timeout) seconds."
        case let .outputLimitExceeded(maxBytes):
            return "Process output exceeded the \(maxBytes)-byte limit."
        }
    }
}

enum ProcessRunner {
    static let defaultTimeout: TimeInterval = 5
    static let defaultMaxOutputBytes: Int = 1 * 1024 * 1024
    static let defaultKillGracePeriod: TimeInterval = 0.25
    private static let postExitDrainGrace: TimeInterval = 0.1
    private static let postKillWaitGrace: TimeInterval = 1.0
    private static let readChunkSize: Int = 64 * 1024

    struct Output: Sendable, Equatable {
        let exitCode: Int32
        let terminationReason: Process.TerminationReason
        let stdout: Data
        let stderr: Data
    }

    static func run(
        _ launchPath: String,
        arguments: [String] = [],
        timeout: TimeInterval = defaultTimeout,
        maxOutputBytes: Int = defaultMaxOutputBytes,
        killGracePeriod: TimeInterval = defaultKillGracePeriod
    ) throws -> Output {
        try run(
            executableURL: URL(fileURLWithPath: launchPath),
            arguments: arguments,
            timeout: timeout,
            maxOutputBytes: maxOutputBytes,
            killGracePeriod: killGracePeriod
        )
    }

    static func run(
        executableURL: URL,
        arguments: [String] = [],
        timeout: TimeInterval = defaultTimeout,
        maxOutputBytes: Int = defaultMaxOutputBytes,
        killGracePeriod: TimeInterval = defaultKillGracePeriod
    ) throws -> Output {
        let semaphore = DispatchSemaphore(value: 0)
        let resultBox = ResultBox()
        runWithCompletion(
            executableURL: executableURL,
            arguments: arguments,
            timeout: timeout,
            maxOutputBytes: maxOutputBytes,
            killGracePeriod: killGracePeriod
        ) { result in
            resultBox.set(result)
            semaphore.signal()
        }
        semaphore.wait()
        return try resultBox.get()
    }

    static func runAsync(
        _ launchPath: String,
        arguments: [String] = [],
        timeout: TimeInterval = defaultTimeout,
        maxOutputBytes: Int = defaultMaxOutputBytes,
        killGracePeriod: TimeInterval = defaultKillGracePeriod
    ) async throws -> Output {
        try await runAsync(
            executableURL: URL(fileURLWithPath: launchPath),
            arguments: arguments,
            timeout: timeout,
            maxOutputBytes: maxOutputBytes,
            killGracePeriod: killGracePeriod
        )
    }

    static func runAsync(
        executableURL: URL,
        arguments: [String] = [],
        timeout: TimeInterval = defaultTimeout,
        maxOutputBytes: Int = defaultMaxOutputBytes,
        killGracePeriod: TimeInterval = defaultKillGracePeriod
    ) async throws -> Output {
        try await withCheckedThrowingContinuation { continuation in
            runWithCompletion(
                executableURL: executableURL,
                arguments: arguments,
                timeout: timeout,
                maxOutputBytes: maxOutputBytes,
                killGracePeriod: killGracePeriod
            ) { result in
                continuation.resume(with: result)
            }
        }
    }

    static func runWithCompletion(
        executableURL: URL,
        arguments: [String] = [],
        timeout: TimeInterval = defaultTimeout,
        maxOutputBytes: Int = defaultMaxOutputBytes,
        killGracePeriod: TimeInterval = defaultKillGracePeriod,
        completion: @escaping @Sendable (Result<Output, Error>) -> Void
    ) {
        guard timeout.isFinite, timeout > 0 else {
            completion(.failure(ProcessRunnerError.timedOut(timeout: timeout)))
            return
        }
        let byteLimit = max(0, maxOutputBytes)
        let killGrace = max(0, killGracePeriod)

        let stdoutPipe: PipePair
        do {
            stdoutPipe = try makePipe()
        } catch {
            completion(.failure(error))
            return
        }
        let stderrPipe: PipePair
        do {
            stderrPipe = try makePipe()
        } catch {
            stdoutPipe.closeBoth()
            completion(.failure(error))
            return
        }

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle(fileDescriptor: stdoutPipe.writeFD, closeOnDealloc: false)
        process.standardError = FileHandle(fileDescriptor: stderrPipe.writeFD, closeOnDealloc: false)

        let queue = DispatchQueue(label: "com.notchisland.process-runner")
        let state = RunnerState(
            process: process,
            stdoutReadFD: stdoutPipe.readFD,
            stderrReadFD: stderrPipe.readFD,
            queue: queue,
            timeout: timeout,
            maxOutputBytes: byteLimit,
            killGracePeriod: killGrace,
            postExitDrainGrace: postExitDrainGrace,
            postKillWaitGrace: postKillWaitGrace,
            readChunkSize: readChunkSize,
            completion: completion
        )

        process.terminationHandler = { proc in
            let status = proc.terminationStatus
            let reason = proc.terminationReason
            queue.async {
                state.handleTermination(status: status, reason: reason)
            }
        }

        // Launch inside queue.sync so terminationHandler's queue.async is strictly
        // ordered after start() configures the read sources and timeout timer.
        var launchError: ProcessRunnerError?
        queue.sync {
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                stdoutPipe.closeBoth()
                stderrPipe.closeBoth()
                launchError = .launchFailed(
                    executable: executableURL.path,
                    reason: error.localizedDescription
                )
                return
            }

            // Close parent's write ends immediately so EOF is observed once the child exits.
            stdoutPipe.closeWrite()
            stderrPipe.closeWrite()
            state.start()
        }

        if let launchError {
            completion(.failure(launchError))
        }
    }

    private final class ResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<Output, Error>?

        func set(_ result: Result<Output, Error>) {
            lock.lock()
            self.result = result
            lock.unlock()
        }

        func get() throws -> Output {
            lock.lock()
            let stored = result
            lock.unlock()
            guard let stored else {
                throw ProcessRunnerError.launchFailed(
                    executable: "",
                    reason: "Process completed without producing a result."
                )
            }
            return try stored.get()
        }
    }

    private struct PipePair {
        let readFD: Int32
        let writeFD: Int32

        func closeWrite() {
            Darwin.close(writeFD)
        }

        func closeBoth() {
            Darwin.close(readFD)
            Darwin.close(writeFD)
        }
    }

    private static func makePipe() throws -> PipePair {
        var fds: [Int32] = [0, 0]
        guard Darwin.pipe(&fds) == 0 else {
            throw ProcessRunnerError.pipeCreationFailed(errno: errno)
        }
        let readFD = fds[0]
        let writeFD = fds[1]

        let readFlags = fcntl(readFD, F_GETFL)
        guard readFlags >= 0, fcntl(readFD, F_SETFL, readFlags | O_NONBLOCK) == 0 else {
            let err = errno
            Darwin.close(readFD)
            Darwin.close(writeFD)
            throw ProcessRunnerError.pipeCreationFailed(errno: err)
        }
        guard fcntl(readFD, F_SETFD, FD_CLOEXEC) == 0 else {
            let err = errno
            Darwin.close(readFD)
            Darwin.close(writeFD)
            throw ProcessRunnerError.pipeCreationFailed(errno: err)
        }
        if writeFD > STDERR_FILENO {
            guard fcntl(writeFD, F_SETFD, FD_CLOEXEC) == 0 else {
                let err = errno
                Darwin.close(readFD)
                Darwin.close(writeFD)
                throw ProcessRunnerError.pipeCreationFailed(errno: err)
            }
        }
        return PipePair(readFD: readFD, writeFD: writeFD)
    }

    // All mutable properties are accessed exclusively on `queue`.
    private final class RunnerState: @unchecked Sendable {
        private enum Stream {
            case stdout
            case stderr
        }

        private let process: Process
        private let stdoutReadFD: Int32
        private let stderrReadFD: Int32
        private let queue: DispatchQueue
        private var completion: (@Sendable (Result<Output, Error>) -> Void)?
        private var selfRetain: RunnerState?
        private let timeout: TimeInterval
        private let maxOutputBytes: Int
        private let killGracePeriod: TimeInterval
        private let postExitDrainGrace: TimeInterval
        private let postKillWaitGrace: TimeInterval
        private var buffer: [UInt8]

        private var stdoutSource: (any DispatchSourceRead)?
        private var stderrSource: (any DispatchSourceRead)?
        private var stdoutClosed = false
        private var stderrClosed = false

        private var stdoutData = Data()
        private var stderrData = Data()

        private var exited = false
        private var exitCode: Int32 = -1
        private var terminationReason: Process.TerminationReason = .exit
        private var terminating = false
        private var finished = false
        private var failure: ProcessRunnerError?

        private var timeoutWorkItem: DispatchWorkItem?
        private var killWorkItem: DispatchWorkItem?
        private var forceFinishWorkItem: DispatchWorkItem?
        private var postExitDrainWorkItem: DispatchWorkItem?

        init(
            process: Process,
            stdoutReadFD: Int32,
            stderrReadFD: Int32,
            queue: DispatchQueue,
            timeout: TimeInterval,
            maxOutputBytes: Int,
            killGracePeriod: TimeInterval,
            postExitDrainGrace: TimeInterval,
            postKillWaitGrace: TimeInterval,
            readChunkSize: Int,
            completion: @escaping @Sendable (Result<Output, Error>) -> Void
        ) {
            self.process = process
            self.stdoutReadFD = stdoutReadFD
            self.stderrReadFD = stderrReadFD
            self.queue = queue
            self.completion = completion
            self.timeout = timeout
            self.maxOutputBytes = maxOutputBytes
            self.killGracePeriod = killGracePeriod
            self.postExitDrainGrace = postExitDrainGrace
            self.postKillWaitGrace = postKillWaitGrace
            self.buffer = [UInt8](repeating: 0, count: readChunkSize)
        }

        func start() {
            // Keep state alive for async callers even after terminationHandler is cleared
            // while postExitDrainWorkItem or forceFinishWorkItem is still pending.
            selfRetain = self
            stdoutSource = makeReadSource(fd: stdoutReadFD, stream: .stdout)
            stderrSource = makeReadSource(fd: stderrReadFD, stream: .stderr)
            stdoutSource?.resume()
            stderrSource?.resume()

            let timeoutItem = DispatchWorkItem { [weak self] in
                guard let self, !self.finished else { return }
                if self.failure == nil {
                    self.failure = .timedOut(timeout: self.timeout)
                }
                self.cancelReadSources()
                self.beginTermination()
            }
            timeoutWorkItem = timeoutItem
            queue.asyncAfter(deadline: .now() + timeout, execute: timeoutItem)
        }

        private func makeReadSource(fd: Int32, stream: Stream) -> any DispatchSourceRead {
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in
                self?.drain(stream: stream)
            }
            source.setCancelHandler {
                Darwin.close(fd)
            }
            return source
        }

        private func drain(stream: Stream) {
            guard !finished, failure == nil else { return }
            let fd: Int32
            switch stream {
            case .stdout:
                guard !stdoutClosed else { return }
                fd = stdoutReadFD
            case .stderr:
                guard !stderrClosed else { return }
                fd = stderrReadFD
            }

            while true {
                let bytesRead = buffer.withUnsafeMutableBytes { rawBuffer in
                    guard let baseAddress = rawBuffer.baseAddress else { return 0 }
                    return Darwin.read(fd, baseAddress, rawBuffer.count)
                }

                if bytesRead > 0 {
                    let currentTotal = stdoutData.count + stderrData.count
                    if bytesRead > maxOutputBytes - currentTotal {
                        failure = .outputLimitExceeded(maxBytes: maxOutputBytes)
                        cancelReadSources()
                        beginTermination()
                        return
                    }
                    buffer.withUnsafeBytes { rawBuffer in
                        guard let baseAddress = rawBuffer.baseAddress else { return }
                        let slice = UnsafeRawBufferPointer(start: baseAddress, count: bytesRead)
                        switch stream {
                        case .stdout:
                            stdoutData.append(contentsOf: slice)
                        case .stderr:
                            stderrData.append(contentsOf: slice)
                        }
                    }
                } else if bytesRead == 0 {
                    closeStream(stream)
                    checkComplete()
                    return
                } else {
                    if errno == EINTR {
                        continue
                    }
                    if errno == EAGAIN || errno == EWOULDBLOCK {
                        return
                    }
                    closeStream(stream)
                    checkComplete()
                    return
                }
            }
        }

        func handleTermination(status: Int32, reason: Process.TerminationReason) {
            guard !finished else { return }
            exited = true
            exitCode = status
            terminationReason = reason
            process.terminationHandler = nil

            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            killWorkItem?.cancel()
            killWorkItem = nil
            forceFinishWorkItem?.cancel()
            forceFinishWorkItem = nil

            if failure != nil {
                cancelReadSources()
                finish()
                return
            }

            drain(stream: .stdout)
            drain(stream: .stderr)
            if finished { return }

            if stdoutClosed && stderrClosed {
                finish()
                return
            }

            // If a grandchild inherited stdout/stderr and kept the write end open,
            // stop waiting for EOF after a short grace period.
            let drainItem = DispatchWorkItem { [weak self] in
                guard let self, !self.finished else { return }
                self.drain(stream: .stdout)
                self.drain(stream: .stderr)
                if self.finished { return }
                self.cancelReadSources()
                self.finish()
            }
            postExitDrainWorkItem = drainItem
            queue.asyncAfter(deadline: .now() + postExitDrainGrace, execute: drainItem)
        }

        private func beginTermination() {
            guard !finished, !terminating else { return }
            terminating = true
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil

            if exited {
                cancelReadSources()
                finish()
                return
            }

            let pid = process.processIdentifier
            if pid > 0 && process.isRunning {
                _ = Darwin.kill(pid, SIGTERM)
            }

            let killItem = DispatchWorkItem { [weak self] in
                guard let self, !self.finished, !self.exited else { return }
                let pid = self.process.processIdentifier
                if self.isChildAliveAndUnreaped(pid: pid) {
                    _ = Darwin.kill(pid, SIGKILL)
                }
            }
            killWorkItem = killItem
            queue.asyncAfter(deadline: .now() + killGracePeriod, execute: killItem)

            let forceItem = DispatchWorkItem { [weak self] in
                guard let self, !self.finished else { return }
                self.process.terminationHandler = nil
                self.cancelReadSources()
                self.finish()
            }
            forceFinishWorkItem = forceItem
            queue.asyncAfter(deadline: .now() + killGracePeriod + postKillWaitGrace, execute: forceItem)
        }

        private func closeStream(_ stream: Stream) {
            switch stream {
            case .stdout:
                guard !stdoutClosed else { return }
                stdoutClosed = true
                stdoutSource?.cancel()
                stdoutSource = nil
            case .stderr:
                guard !stderrClosed else { return }
                stderrClosed = true
                stderrSource?.cancel()
                stderrSource = nil
            }
        }

        private func cancelReadSources() {
            closeStream(.stdout)
            closeStream(.stderr)
        }

        private func checkComplete() {
            if exited && stdoutClosed && stderrClosed {
                finish()
            }
        }

        private func isChildAliveAndUnreaped(pid: pid_t) -> Bool {
            guard pid > 0, !exited, process.isRunning else { return false }
            var wstatus: Int32 = 0
            while true {
                let waited = Darwin.waitpid(pid, &wstatus, WNOHANG)
                if waited == 0 {
                    return true
                }
                if waited < 0 && errno == EINTR {
                    continue
                }
                // waited > 0: child already exited; waited == -1 (e.g. ECHILD): already reaped or unknown.
                return false
            }
        }

        private func finish() {
            guard !finished else { return }
            finished = true

            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            killWorkItem?.cancel()
            killWorkItem = nil
            forceFinishWorkItem?.cancel()
            forceFinishWorkItem = nil
            postExitDrainWorkItem?.cancel()
            postExitDrainWorkItem = nil

            let result: Result<Output, Error>
            if let failure {
                result = .failure(failure)
            } else {
                result = .success(Output(
                    exitCode: exitCode,
                    terminationReason: terminationReason,
                    stdout: stdoutData,
                    stderr: stderrData
                ))
            }

            let onComplete = completion
            completion = nil
            selfRetain = nil
            onComplete?(result)
        }
    }
}
