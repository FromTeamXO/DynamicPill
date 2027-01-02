import AppKit
import Darwin
import Foundation

enum ScreenCaptureMode: String, CaseIterable, Identifiable, Sendable {
    case selection
    case window
    case fullScreen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .selection: "Selection"
        case .window: "Window"
        case .fullScreen: "Full Screen"
        }
    }

    var symbol: String {
        switch self {
        case .selection: "viewfinder"
        case .window: "macwindow"
        case .fullScreen: "rectangle.dashed"
        }
    }

    var cliArguments: [String] {
        switch self {
        case .selection: ["-i", "-x"]
        case .window: ["-W", "-x"]
        case .fullScreen: ["-x"]
        }
    }
}

/// One-tap macOS screen capture directly to clipboard and optional DropTray shelf.
/// Invokes `/usr/sbin/screencapture` with argument arrays (zero shell interpolation) and zero background polling.
@MainActor
final class ScreenCaptureController: ObservableObject {
    nonisolated static let executablePath = "/usr/sbin/screencapture"
    typealias CommandExecutor = @Sendable ([String], TimeInterval) async throws -> ProcessRunner.Output

    @Published private(set) var isCapturing: Bool = false
    @Published private(set) var lastCapturedURL: URL?
    @Published private(set) var lastError: String?

    /// Called with `(message, isError)` after capture completes or fails.
    var onStatus: ((String, Bool) -> Void)?

    private let executor: CommandExecutor
    private let outputDirectory: URL

    init(
        executor: @escaping CommandExecutor = ScreenCaptureController.defaultExecutor,
        outputDirectory: URL? = nil
    ) {
        self.executor = executor
        if let outputDirectory {
            self.outputDirectory = outputDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.outputDirectory = appSupport.appendingPathComponent("NotchIsland/Captures", isDirectory: true)
        }
    }

    nonisolated static func defaultExecutor(arguments: [String], timeout: TimeInterval) async throws -> ProcessRunner.Output {
        try await ProcessRunner.runAsync(executablePath, arguments: arguments, timeout: timeout)
    }

    nonisolated static func arguments(for mode: ScreenCaptureMode, outputPath: String) -> [String] {
        mode.cliArguments + [outputPath]
    }

    nonisolated static func sanitizedCaptureURL(in directory: URL, timestamp: Date = Date()) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let baseName = "Capture-\(formatter.string(from: timestamp)).png"

        let canonicalDir = directory.resolvingSymlinksInPath().standardizedFileURL
        let prefix = canonicalDir.path.hasSuffix("/") ? canonicalDir.path : canonicalDir.path + "/"
        let candidate = canonicalDir.appendingPathComponent(baseName, isDirectory: false)
        let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
        if resolved.path.hasPrefix(prefix) {
            return resolved
        }
        return canonicalDir.appendingPathComponent("Capture-\(UUID().uuidString.prefix(8)).png", isDirectory: false)
    }

    @discardableResult
    func capture(
        mode: ScreenCaptureMode,
        tray: DropTrayManager? = nil,
        pasteboard: NSPasteboard? = .general
    ) async -> URL? {
        guard !isCapturing else { return nil }
        isCapturing = true
        lastError = nil
        defer { isCapturing = false }

        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: outputDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            let msg = "Unable to prepare capture folder"
            lastError = msg
            onStatus?(msg, true)
            return nil
        }

        let destination = Self.uniqueCaptureURL(in: outputDirectory)
        let args = Self.arguments(for: mode, outputPath: destination.path)

        let result: ProcessRunner.Output
        do {
            result = try await executor(args, 60)
        } catch {
            Self.removeIfEmptyOrMissing(destination)
            let msg = "Screen capture failed"
            lastError = msg
            onStatus?(msg, true)
            return nil
        }

        // User cancelling interactive selection commonly exits 0 (no file) or 1 (no file).
        guard result.exitCode == 0 else {
            Self.removeIfEmptyOrMissing(destination)
            let trimmedError = String(decoding: result.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedError.isEmpty {
                lastError = trimmedError
                onStatus?(trimmedError, true)
            }
            return nil
        }

        guard let pngData = Self.readRegularFileNoFollow(at: destination), !pngData.isEmpty else {
            Self.removeIfEmptyOrMissing(destination)
            return nil
        }

        if let pasteboard, let image = NSImage(data: pngData) {
            pasteboard.clearContents()
            _ = pasteboard.writeObjects([image])
        }

        if let tray {
            _ = tray.addFiles(urls: [destination])
        }

        lastCapturedURL = destination
        let message = tray != nil ? "Screenshot copied & staged" : "Screenshot copied"
        onStatus?(message, false)
        return destination
    }

    nonisolated private static func uniqueCaptureURL(in directory: URL) -> URL {
        let primary = sanitizedCaptureURL(in: directory)
        guard FileManager.default.fileExists(atPath: primary.path) else {
            return primary
        }
        let stem = primary.deletingPathExtension().lastPathComponent
        let canonicalDir = directory.resolvingSymlinksInPath().standardizedFileURL
        return canonicalDir.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(5)).png", isDirectory: false)
    }

    nonisolated private static func readRegularFileNoFollow(at url: URL) -> Data? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }

        var info = stat()
        guard Darwin.fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }
        let size = max(0, Int(info.st_size))
        guard size > 0, size <= 64 * 1024 * 1024 else { return nil }

        var buffer = [UInt8](repeating: 0, count: size)
        var readTotal = 0
        while readTotal < size {
            let chunk = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.read(fd, base.advanced(by: readTotal), size - readTotal)
            }
            if chunk > 0 {
                readTotal += chunk
            } else if chunk == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }
        return Data(buffer.prefix(readTotal))
    }

    nonisolated private static func removeIfEmptyOrMissing(_ url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        if let attrs = try? fm.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber,
           size.intValue > 0 {
            return
        }
        try? fm.removeItem(at: url)
    }
}
