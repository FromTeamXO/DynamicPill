import Darwin
import Foundation

/// Watches the user's macOS screenshot directory using `O_EVTONLY|O_CLOEXEC|O_DIRECTORY|O_NOFOLLOW`
/// and stages newly created screenshots without polling. Off by default.
@MainActor
final class ScreenshotWatcher: ObservableObject {
    @Published private(set) var isEnabled = false

    private let onStage: @MainActor (URL) -> Void
    private var directoryURL: URL?
    private var knownFiles = Set<String>()
    nonisolated(unsafe) private var source: DispatchSourceFileSystemObject?
    private var directoryFD: Int32 = -1

    init(
        directory: URL? = nil,
        onStage: @escaping @MainActor (URL) -> Void
    ) {
        self.directoryURL = directory
        self.onStage = onStage
    }

    deinit {
        source?.cancel()
    }

    static func defaultScreenshotDirectory() -> URL {
        if let configured = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !configured.isEmpty {
            let expanded = (configured as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    static func isScreenshotFilename(_ name: String) -> Bool {
        guard !name.isEmpty, !name.hasPrefix(".") else { return false }
        let lower = name.lowercased()
        let matchesPrefix = lower.hasPrefix("screenshot") || lower.hasPrefix("screen shot")
        let matchesExt = lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
        return matchesPrefix && matchesExt
    }

    func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if enabled {
            startWatching()
        } else {
            stopWatching()
        }
    }

    private func startWatching() {
        stopWatching()
        let dir = directoryURL ?? Self.defaultScreenshotDirectory()
        directoryURL = dir

        let fd = open(dir.path, O_EVTONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { return }
        directoryFD = fd
        knownFiles = snapshotMatchingFiles(in: dir)

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .extend],
            queue: .main
        )
        dispatchSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.scanForNewScreenshots()
            }
        }
        dispatchSource.setCancelHandler {
            close(fd)
        }
        source = dispatchSource
        dispatchSource.resume()
    }

    private func stopWatching() {
        if let source {
            source.cancel()
            self.source = nil
            self.directoryFD = -1
        } else if directoryFD >= 0 {
            close(directoryFD)
            directoryFD = -1
        }
        knownFiles.removeAll()
    }

    private func scanForNewScreenshots() {
        guard isEnabled, let dir = directoryURL else { return }
        let current = snapshotMatchingFiles(in: dir)
        let added = current.subtracting(knownFiles).sorted()
        knownFiles = current

        for name in added {
            let fileURL = dir.appendingPathComponent(name)
            var st = stat()
            guard lstat(fileURL.path, &st) == 0,
                  (st.st_mode & S_IFMT) == S_IFREG else {
                continue
            }
            onStage(fileURL)
        }
    }

    private func snapshotMatchingFiles(in dir: URL) -> Set<String> {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return []
        }
        return Set(names.filter { Self.isScreenshotFilename($0) })
    }
}
