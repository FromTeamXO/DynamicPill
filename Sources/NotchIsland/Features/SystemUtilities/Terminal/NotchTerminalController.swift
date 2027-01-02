import Combine
import Darwin
import Foundation

/// On-demand interactive PTY shell for the Dynamic Pill Tools tab.
/// Never spawns a shell on `init`, strips ANSI escapes cleanly, bounds memory usage,
/// and tears down the PTY/child process unconditionally on stop, sleep, shutdown, or `deinit`.
@MainActor
final class NotchTerminalController: ObservableObject {
    nonisolated static let maxBufferBytes = 128 * 1024
    nonisolated static let maxLines = 250
    nonisolated static let defaultShellPath = "/bin/zsh"
    nonisolated static let allowedShells: Set<String> = [
        "/bin/zsh",
        "/bin/bash",
        "/bin/sh",
        "/opt/homebrew/bin/fish",
        "/usr/local/bin/fish"
    ]

    @Published private(set) var isRunning: Bool = false
    @Published private(set) var outputText: String = ""
    @Published private(set) var currentShell: String
    @Published private(set) var lastError: String?

    private let ioQueue = DispatchQueue(label: "com.dynamicpill.notch-terminal.io")
    nonisolated(unsafe) private var session: TerminalSession?
    private var sessionGeneration: UInt64 = 0

    init(shell: String? = nil) {
        self.currentShell = Self.resolvedShellPath(shell ?? ProcessInfo.processInfo.environment["SHELL"])
    }

    deinit {
        let existing = session
        session = nil
        existing?.terminate()
    }

    /// Validates `candidate` against the allowlisted shells and verifies it is executable.
    /// Falls back to `/bin/zsh`.
    nonisolated static func resolvedShellPath(_ candidate: String?) -> String {
        guard let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              allowedShells.contains(trimmed),
              FileManager.default.isExecutableFile(atPath: trimmed) else {
            return defaultShellPath
        }
        return trimmed
    }

    /// Strips CSI, OSC, and simple ESC sequences, normalizes `\r\n`/`\r` to `\n`,
    /// and removes stray non-printable control characters so output renders cleanly in SwiftUI `Text`.
    nonisolated static func stripANSI(_ raw: String) -> String {
        var result: [UnicodeScalar] = []
        result.reserveCapacity(raw.unicodeScalars.count)

        let scalars = Array(raw.unicodeScalars)
        var i = 0
        let count = scalars.count

        while i < count {
            let s = scalars[i]
            if s.value == 0x1B { // ESC
                if i + 1 >= count {
                    break
                }
                let next = scalars[i + 1].value
                if next == 0x5B { // CSI: ESC [ ... [@-~]
                    i += 2
                    while i < count {
                        let v = scalars[i].value
                        i += 1
                        if v >= 0x40 && v <= 0x7E {
                            break
                        }
                    }
                    continue
                } else if next == 0x5D { // OSC: ESC ] ... (BEL or ESC \)
                    i += 2
                    while i < count {
                        let v = scalars[i].value
                        if v == 0x07 {
                            i += 1
                            break
                        }
                        if v == 0x1B && i + 1 < count && scalars[i + 1].value == 0x5C {
                            i += 2
                            break
                        }
                        i += 1
                    }
                    continue
                } else if next == 0x28 || next == 0x29 || next == 0x23 { // Charset selector: ESC ( X
                    i = min(count, i + 3)
                    continue
                } else if next >= 0x40 && next <= 0x5F { // 2-byte ESC sequence
                    i += 2
                    continue
                } else {
                    i += 1
                    continue
                }
            } else if s.value == 0x0D { // CR or CRLF
                result.append(UnicodeScalar(0x0A)!)
                if i + 1 < count && scalars[i + 1].value == 0x0A {
                    i += 2
                } else {
                    i += 1
                }
                continue
            } else if s.value == 0x0A || s.value == 0x09 || s.value >= 0x20 {
                result.append(s)
            }
            i += 1
        }

        return String(String.UnicodeScalarView(result))
    }

    /// Appends `chunk` to `existing` while capping the result to at most `maxLines` lines
    /// and `maxBytes` UTF-8 bytes (preserving valid UTF-8 character boundaries).
    nonisolated static func appendBounded(
        _ existing: String,
        chunk: String,
        maxBytes: Int = maxBufferBytes,
        maxLines: Int = maxLines
    ) -> String {
        guard maxBytes > 0, maxLines > 0 else { return "" }
        var combined = existing + chunk

        let parts = combined.components(separatedBy: "\n")
        let hasTrailingNewline = parts.last == ""
        let maxParts = hasTrailingNewline ? maxLines + 1 : maxLines
        if parts.count > maxParts {
            combined = parts.suffix(maxParts).joined(separator: "\n")
        }

        let utf8 = Array(combined.utf8)
        if utf8.count > maxBytes {
            var startIndex = utf8.count - maxBytes
            // Skip any leading UTF-8 continuation bytes so we never split a multi-byte scalar.
            while startIndex < utf8.count && (utf8[startIndex] & 0b1100_0000) == 0b1000_0000 {
                startIndex += 1
            }
            combined = String(decoding: utf8[startIndex...], as: UTF8.self)
        }
        return combined
    }

    func start() {
        guard !isRunning else { return }
        lastError = nil

        let shellPath = Self.resolvedShellPath(currentShell)
        currentShell = shellPath
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path

        // Pre-allocate all C strings and pointer arrays before forkpty() so the child
        // performs zero heap allocations or Objective-C calls between fork and execve.
        let cShell = strdup(shellPath)
        let cArg0 = strdup(shellPath)
        let cArg1 = strdup("-i")
        let cHome = strdup(homePath)
        guard let cShell, let cArg0, let cArg1, let cHome else {
            free(cShell)
            free(cArg0)
            free(cArg1)
            free(cHome)
            lastError = "Failed to allocate shell launch arguments."
            return
        }

        let envStrings = Self.buildChildEnvironment(shellPath: shellPath, homePath: homePath)
        let cEnvItems = envStrings.compactMap { strdup($0) }
        let envp = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: cEnvItems.count + 1)
        for (idx, item) in cEnvItems.enumerated() {
            envp[idx] = item
        }
        envp[cEnvItems.count] = nil

        let argv = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: 3)
        argv[0] = cArg0
        argv[1] = cArg1
        argv[2] = nil

        defer {
            free(cShell)
            free(cArg0)
            free(cArg1)
            free(cHome)
            for item in cEnvItems { free(item) }
            envp.deallocate()
            argv.deallocate()
        }

        var winSize = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
        var fd: Int32 = -1
        let pid = Darwin.forkpty(&fd, nil, nil, &winSize)

        if pid == 0 {
            // Child process: async-signal-safe calls only.
            _ = Darwin.chdir(cHome)
            _ = Darwin.execve(cShell, argv, envp)
            Darwin._exit(127)
        }

        if pid < 0 {
            let err = errno
            if fd >= 0 { Darwin.close(fd) }
            lastError = "Failed to start PTY shell (errno \(err))."
            isRunning = false
            return
        }

        let flags = fcntl(fd, F_GETFL)
        if flags >= 0 {
            _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)

        sessionGeneration &+= 1
        let gen = sessionGeneration
        let newSession = TerminalSession(
            fd: fd,
            pid: pid,
            queue: ioQueue,
            onOutput: { [weak self] chunk in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionGeneration == gen else { return }
                    let cleaned = Self.stripANSI(chunk)
                    guard !cleaned.isEmpty else { return }
                    self.outputText = Self.appendBounded(self.outputText, chunk: cleaned)
                }
            },
            onExit: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionGeneration == gen else { return }
                    self.session = nil
                    self.isRunning = false
                }
            }
        )
        session = newSession
        isRunning = true
        newSession.start()
    }

    func sendCommand(_ command: String) {
        sendRaw(Data((command + "\n").utf8))
    }

    func sendRaw(_ bytes: Data) {
        guard isRunning, !bytes.isEmpty, let session else { return }
        session.write(bytes)
    }

    func sendInterrupt() {
        sendRaw(Data([0x03]))
    }

    func clearOutput() {
        outputText = ""
    }

    func stop() {
        sessionGeneration &+= 1
        let existing = session
        session = nil
        isRunning = false
        existing?.terminate()
    }

    private static func buildChildEnvironment(shellPath: String, homePath: String) -> [String] {
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["SHELL"] = shellPath
        env["HOME"] = homePath
        if env["PATH"]?.isEmpty != false {
            env["PATH"] = "/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        }
        if env["LANG"]?.isEmpty != false {
            env["LANG"] = "en_US.UTF-8"
        }
        return env.map { "\($0.key)=\($0.value)" }
    }
}

/// Owns the PTY master descriptor, child PID, and read source exclusively on `queue`
/// so reads, writes, cancellation, and reaping remain completely race-free.
private final class TerminalSession: @unchecked Sendable {
    private let fd: Int32
    private let pid: pid_t
    private let queue: DispatchQueue
    private let onOutput: @Sendable (String) -> Void
    private let onExit: @Sendable () -> Void

    private var readSource: (any DispatchSourceRead)?
    private var isClosed = false
    private var buffer = [UInt8](repeating: 0, count: 16 * 1024)

    init(
        fd: Int32,
        pid: pid_t,
        queue: DispatchQueue,
        onOutput: @escaping @Sendable (String) -> Void,
        onExit: @escaping @Sendable () -> Void
    ) {
        self.fd = fd
        self.pid = pid
        self.queue = queue
        self.onOutput = onOutput
        self.onExit = onExit
    }

    func start() {
        queue.async { [self] in
            guard !isClosed else {
                Darwin.close(fd)
                return
            }
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in
                self?.drainRead()
            }
            let descriptor = fd
            source.setCancelHandler {
                Darwin.close(descriptor)
            }
            readSource = source
            source.resume()
        }
    }

    func write(_ data: Data) {
        queue.async { [self] in
            guard !isClosed else { return }
            data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var written = 0
                let total = rawBuffer.count
                var retries = 0
                while written < total {
                    let count = Darwin.write(fd, base.advanced(by: written), total - written)
                    if count > 0 {
                        written += count
                    } else if count < 0 && errno == EINTR {
                        continue
                    } else if count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK), retries < 4 {
                        retries += 1
                        usleep(2_000)
                    } else {
                        break
                    }
                }
            }
        }
    }

    func terminate() {
        queue.async { [self] in
            guard !isClosed else { return }
            isClosed = true
            let source = readSource
            readSource = nil
            if let source {
                source.cancel()
            } else {
                Darwin.close(fd)
            }
            reapChild(signalFirst: true)
            onExit()
        }
    }

    private func drainRead() {
        guard !isClosed else { return }
        while true {
            let count = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                guard let base = rawBuffer.baseAddress else { return 0 }
                return Darwin.read(fd, base, rawBuffer.count)
            }
            if count > 0 {
                let chunk = String(decoding: buffer[..<count], as: UTF8.self)
                onOutput(chunk)
            } else if count == 0 {
                handleEOF()
                return
            } else {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { return }
                handleEOF()
                return
            }
        }
    }

    private func handleEOF() {
        guard !isClosed else { return }
        isClosed = true
        let source = readSource
        readSource = nil
        source?.cancel()
        reapChild(signalFirst: false)
        onExit()
    }

    private func reapChild(signalFirst: Bool) {
        let child = pid
        guard child > 0 else { return }
        DispatchQueue.global(qos: .utility).async {
            var status: Int32 = 0
            if Darwin.waitpid(child, &status, WNOHANG) != 0 {
                return
            }
            if signalFirst {
                _ = Darwin.kill(child, SIGHUP)
            }
            for _ in 0..<10 {
                usleep(25_000)
                if Darwin.waitpid(child, &status, WNOHANG) != 0 {
                    return
                }
            }
            if signalFirst {
                _ = Darwin.kill(child, SIGTERM)
                for _ in 0..<10 {
                    usleep(25_000)
                    if Darwin.waitpid(child, &status, WNOHANG) != 0 {
                        return
                    }
                }
            }
            // Final non-blocking check; avoid hanging indefinitely if a child is in uninterruptible sleep.
            _ = Darwin.waitpid(child, &status, WNOHANG)
        }
    }
}
