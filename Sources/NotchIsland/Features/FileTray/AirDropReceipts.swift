import AppKit
import Darwin
import Foundation

// The optional watcher reads only top-level names and transfer metadata on new items.
// A file named "AirDrop" or a regular browser download is not a transfer signal.
enum ReceiptMetadata {
    static func isAirDrop(_ raw: String) -> Bool {
        let fields = raw.split(separator: ";", omittingEmptySubsequences: false)
        guard fields.count >= 3 else { return false }
        return ["airdrop", "sharingd", "com.apple.sharingd", "com.apple.airdrop"].contains(fields[2].lowercased())
    }

    static func hasAirDropMarker(_ file: URL) -> Bool {
        var bytes = [UInt8](repeating: 0, count: 2048)
        let size = bytes.withUnsafeMutableBytes { buffer in
            getxattr(file.path, "com.apple.quarantine", buffer.baseAddress, buffer.count, 0, XATTR_NOFOLLOW)
        }
        guard size > 0 else { return false }
        return isAirDrop(String(decoding: bytes.prefix(size), as: UTF8.self))
    }
}

@MainActor
final class AirDropReceipts: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var unavailable = false
    @Published private(set) var latest: URL?
    @Published private(set) var latestDownload: URL?
    var regularDownloadsEnabled = false
    private var watch: DispatchSourceFileSystemObject?
    private var folder: URL?
    private var known = Set<URL>()
    private var rescan: Task<Void, Never>?
    private var firstPendingEventAt: ContinuousClock.Instant?
    private var retry: Task<Void, Never>?
    private var expires: Task<Void, Never>?
    private var downloadExpires: Task<Void, Never>?
    private var pending = Set<URL>()
    private static let scanDebounce: Duration = .milliseconds(350)
    private static let scanMaxWait: Duration = .seconds(1)
    private static let preference = "showIncomingAirDrop"
    private static let inProgressExtensions: Set<String> = ["download", "crdownload", "part", "tmp"]
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if defaults?.bool(forKey: Self.preference) == true { setEnabled(true) }
    }

    func setRegularDownloadsEnabled(_ value: Bool) {
        regularDownloadsEnabled = value
        if !value {
            dismissLatestDownload()
            if defaults?.bool(forKey: Self.preference) != true && watch != nil {
                stop()
            }
        } else if watch == nil,
                  let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            start(in: directory)
        }
    }

    func dismissLatestDownload() {
        downloadExpires?.cancel()
        downloadExpires = nil
        latestDownload = nil
    }

    func revealLatestDownload() {
        guard let url = latestDownload else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func setEnabled(_ value: Bool) {
        stop()
        unavailable = false
        defaults?.set(value, forKey: Self.preference)
        if (value || regularDownloadsEnabled),
           let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            start(in: directory)
        }
    }

    func start(in directory: URL) {
        guard watch == nil else { return }
        let fd = open(directory.path, O_EVTONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { unavailable = true; return }
        guard let names = listing(directory) else {
            close(fd)
            unavailable = true
            return
        }
        folder = directory
        known = names
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: [.write, .rename, .delete], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.scheduleScan() }
        }
        watch = source
        enabled = true
        source.resume()
    }

    private func listing(_ directory: URL) -> Set<URL>? {
        guard let urls = try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        return Set(urls)
    }

    private func scheduleScan() {
        let now = ContinuousClock.now
        let first = firstPendingEventAt ?? now
        firstPendingEventAt = first
        let remainingMax = Self.scanMaxWait - first.duration(to: now)
        if remainingMax <= .zero {
            rescan?.cancel()
            performScan()
            return
        }
        let delay = min(Self.scanDebounce, remainingMax)
        rescan?.cancel()
        rescan = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.performScan()
        }
    }

    private func performScan() {
        rescan = nil
        firstPendingEventAt = nil
        guard let folder else { return }
        guard let entries = listing(folder) else { stop(); unavailable = true; return }
        pending.formUnion(entries.subtracting(known))
        known = entries
        checkPending()
        // Finder can finish writing metadata just after the final rename.
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.checkPending()
            self?.pending.removeAll()
        }
    }

    private func checkPending() {
        for url in pending {
            if ReceiptMetadata.hasAirDropMarker(url) {
                latest = url
                pending.remove(url)
                expires?.cancel()
                expires = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(15))
                    if !Task.isCancelled { self?.latest = nil }
                }
            } else if regularDownloadsEnabled, Self.isRegularDownload(url) {
                latestDownload = url
                pending.remove(url)
                downloadExpires?.cancel()
                downloadExpires = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(12))
                    if !Task.isCancelled { self?.latestDownload = nil }
                }
            }
        }
    }

    static func isRegularDownload(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard !name.isEmpty, !name.hasPrefix(".") else { return false }
        let ext = url.pathExtension.lowercased()
        guard !inProgressExtensions.contains(ext) else { return false }
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG
    }

    private func stop() {
        watch?.cancel()
        watch = nil
        folder = nil
        known.removeAll()
        pending.removeAll()
        rescan?.cancel()
        rescan = nil
        firstPendingEventAt = nil
        retry?.cancel()
        retry = nil
        expires?.cancel()
        expires = nil
        downloadExpires?.cancel()
        downloadExpires = nil
        latest = nil
        latestDownload = nil
        enabled = false
    }
}
