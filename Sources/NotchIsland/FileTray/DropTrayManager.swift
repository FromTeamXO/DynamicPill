import AppKit
import Combine
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct TrayItem: Identifiable, Codable, Equatable {
    let id: UUID
    let fileName: String
    let filePath: String
    let addedAt: Date

    var url: URL {
        URL(fileURLWithPath: filePath)
    }
}

@MainActor
final class DropTrayManager: ObservableObject {
    @Published private(set) var items: [TrayItem] = []

    private let trayDirectory: URL
    private let manifestURL: URL
    private let maxCopyBytes: Int64 = 250 * 1024 * 1024
    static let maxManifestBytes: Int = 4 * 1024 * 1024
    static let maxPastedImageBytes: Int = 25 * 1024 * 1024
    nonisolated static let maxPastedImageDimension: Int = 16_384
    nonisolated static let maxPastedImagePixels: Int64 = 64 * 1024 * 1024
    static let maxPastedTextBytes: Int = 5 * 1024 * 1024
    nonisolated static let manifestFileName = "tray_items.json"

    private enum SkipReason: Hashable, Sendable {
        case hidden
        case symlink
        case specialFile
        case unavailable
    }

    private enum ImportResult: Sendable {
        case imported(TrayItem)
        case skipped(SkipReason)
    }

    @Published private(set) var notice: String?
    private var noticeTask: Task<Void, Never>?

    private func notify(_ text: String?) {
        noticeTask?.cancel()
        notice = text
        guard text != nil else { return }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    init(directory: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = directory ?? appSupport.appendingPathComponent("NotchIsland/Tray", isDirectory: true)
        self.trayDirectory = dir
        self.manifestURL = dir.appendingPathComponent(Self.manifestFileName)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
    }

    static func files(in board: NSPasteboard) -> [URL] {
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        var seen = Set<URL>()
        return urls.map(\.standardizedFileURL).filter { $0.isFileURL && seen.insert($0).inserted }
    }

    @Published private var pending = Set<String>()
    var importing: Bool { !pending.isEmpty }
    @discardableResult
    func addFiles(urls: [URL]) -> Task<Void, Never> {
        let sources = urls.filter { $0.isFileURL }.map(\.standardizedFileURL).filter { url in
            !items.contains(where: { $0.filePath == url.path }) && pending.insert(url.path).inserted
        }
        guard !sources.isEmpty else { return Task {} }
        notify(nil)
        let directory = trayDirectory
        let limit = maxCopyBytes
        return Task {
            // Keep disk I/O off the main thread while the panel opens.
            let results = await Task.detached(priority: .userInitiated) {
                sources.map { Self.importItem(from: $0, directory: directory, limit: limit) }
            }.value
            var batch: [TrayItem] = []
            var skipped = Set<SkipReason>()
            for result in results {
                switch result {
                case .imported(let item):
                    batch.append(item)
                case .skipped(let reason):
                    skipped.insert(reason)
                }
            }
            for url in sources { pending.remove(url.path) }
            if !batch.isEmpty {
                items.insert(contentsOf: batch, at: 0)
                save()
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
            }
            if let message = Self.skipNotice(for: skipped) {
                notify(message)
            }
        }
    }

    func pasteFromClipboard(_ pb: NSPasteboard = .general) {
        notify(nil)
        let urls = Self.files(in: pb)
        if !urls.isEmpty {
            addFiles(urls: urls)
            return
        }
        let imageTypes = Self.imagePasteboardTypes(in: pb)
        if !imageTypes.isEmpty {
            for type in imageTypes {
                guard let rawData = pb.data(forType: type) else { continue }
                if rawData.count > Self.maxPastedImageBytes {
                    notify("Pasted image exceeds 25 MB limit")
                    return
                }
                if Self.exceedsImageDimensionLimit(rawData) {
                    notify("Pasted image dimensions exceed limit")
                    return
                }
            }
            if let image = NSImage(pasteboard: pb),
               let tiff = image.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                guard png.count <= Self.maxPastedImageBytes else {
                    notify("Pasted image exceeds 25 MB limit")
                    return
                }
                let name = "Pasted-\(timestampString()).png"
                if let dest = Self.writeSecureUnique(data: png, fileName: name, directory: trayDirectory) {
                    items.insert(TrayItem(id: UUID(), fileName: dest.lastPathComponent, filePath: dest.path, addedAt: Date()), at: 0)
                    save()
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                    return
                }
            }
        }
        if let text = pb.string(forType: .string) {
            if text.utf8.count > Self.maxPastedTextBytes {
                notify("Pasted text exceeds 5 MB limit")
                return
            }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let name = "Clip-\(timestampString()).txt"
                if let dest = Self.writeSecureUnique(data: Data(text.utf8), fileName: name, directory: trayDirectory) {
                    items.insert(TrayItem(id: UUID(), fileName: dest.lastPathComponent, filePath: dest.path, addedAt: Date()), at: 0)
                    save()
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                    return
                }
            }
        }
        notify("Copy a file, image or text first")
    }

    func remove(_ item: TrayItem) {
        items.removeAll { $0.id == item.id }
        removeIfContained(item)
        save()
    }

    func clearAll() {
        for item in items {
            removeIfContained(item)
        }
        items.removeAll()
        save()
    }

    func reveal(_ item: TrayItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    func open(_ item: TrayItem) {
        NSWorkspace.shared.open(item.url)
    }

    func icon(for item: TrayItem) -> NSImage {
        NSWorkspace.shared.icon(forFile: item.filePath)
    }

    nonisolated static func isContained(_ candidateURL: URL, in directory: URL) -> Bool {
        let canonicalDir = canonicalURL(for: directory).path
        let canonicalCandidate = canonicalURL(for: candidateURL).path
        let normalizedDir = canonicalDir.count > 1 && canonicalDir.hasSuffix("/")
            ? String(canonicalDir.dropLast())
            : canonicalDir
        let prefix = normalizedDir == "/" ? "/" : normalizedDir + "/"
        return canonicalCandidate != normalizedDir && canonicalCandidate.hasPrefix(prefix)
    }

    private func removeIfContained(_ item: TrayItem) {
        guard !Self.isSymbolicLink(atPath: item.filePath),
              Self.isContained(item.url, in: trayDirectory) else {
            return
        }
        try? FileManager.default.removeItem(at: item.url)
    }

    nonisolated private static func canonicalURL(for url: URL) -> URL {
        if let resolved = Darwin.realpath(url.path, nil) {
            defer { Darwin.free(resolved) }
            return URL(fileURLWithPath: String(cString: resolved)).standardizedFileURL
        }
        return url.resolvingSymlinksInPath().standardizedFileURL
    }

    nonisolated private static func parentCanonicalURL(for url: URL) -> URL {
        let standardized = url.standardizedFileURL
        let parent = canonicalURL(for: standardized.deletingLastPathComponent())
        return parent.appendingPathComponent(standardized.lastPathComponent)
    }

    nonisolated private static func itemExistsOnDisk(atPath path: String) -> Bool {
        var st = stat()
        return Darwin.lstat(path, &st) == 0
    }

    nonisolated private static func isSymbolicLink(atPath path: String) -> Bool {
        var st = stat()
        guard Darwin.lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    nonisolated private static func skipNotice(for reasons: Set<SkipReason>) -> String? {
        guard !reasons.isEmpty else { return nil }
        if reasons.count > 1 {
            return "Some files were skipped (unsupported, hidden, or unavailable)"
        }
        switch reasons.first {
        case .hidden:
            return "Hidden files cannot be added to the tray"
        case .symlink:
            return "Symbolic links cannot be added to the tray"
        case .specialFile:
            return "Special files cannot be added to the tray"
        case .unavailable, .none:
            return "Some files were unavailable"
        }
    }

    nonisolated private static func importItem(from sourceURL: URL, directory: URL, limit: Int64) -> ImportResult {
        let fileName = sourceURL.lastPathComponent
        guard !fileName.isEmpty else { return .skipped(.unavailable) }
        guard !fileName.hasPrefix(".") else { return .skipped(.hidden) }

        var st = stat()
        guard Darwin.lstat(sourceURL.path, &st) == 0 else {
            return .skipped(.unavailable)
        }

        switch st.st_mode & S_IFMT {
        case S_IFLNK:
            return .skipped(.symlink)
        case S_IFDIR:
            return .imported(TrayItem(id: UUID(), fileName: fileName, filePath: sourceURL.path, addedAt: Date()))
        case S_IFREG:
            if Int64(st.st_size) > limit {
                return .imported(TrayItem(id: UUID(), fileName: fileName, filePath: sourceURL.path, addedAt: Date()))
            }
            return copyRegularFile(from: sourceURL, fileName: fileName, directory: directory, limit: limit)
        default:
            return .skipped(.specialFile)
        }
    }

    nonisolated private static func copyRegularFile(from sourceURL: URL, fileName: String, directory: URL, limit: Int64) -> ImportResult {
        let srcFD = Darwin.open(sourceURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard srcFD >= 0 else {
            return .skipped(errno == ELOOP ? .symlink : .unavailable)
        }
        defer { Darwin.close(srcFD) }

        var fst = stat()
        guard Darwin.fstat(srcFD, &fst) == 0 else {
            return .skipped(.unavailable)
        }
        guard (fst.st_mode & S_IFMT) == S_IFREG else {
            return .skipped(.specialFile)
        }
        if Int64(fst.st_size) > limit {
            return .imported(TrayItem(id: UUID(), fileName: fileName, filePath: sourceURL.path, addedAt: Date()))
        }

        guard let destination = openUniqueDestination(for: fileName, directory: directory) else {
            return .skipped(.unavailable)
        }
        let copyStatus = fcopyfile(srcFD, destination.fd, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_XATTR))
        var dstStat = stat()
        let statStatus = Darwin.fstat(destination.fd, &dstStat)
        Darwin.close(destination.fd)

        guard copyStatus == 0, statStatus == 0 else {
            Darwin.unlink(destination.url.path)
            return .skipped(.unavailable)
        }
        if Int64(dstStat.st_size) > limit {
            Darwin.unlink(destination.url.path)
            return .imported(TrayItem(id: UUID(), fileName: fileName, filePath: sourceURL.path, addedAt: Date()))
        }
        return .imported(TrayItem(id: UUID(), fileName: fileName, filePath: destination.url.path, addedAt: Date()))
    }

    nonisolated private static func imagePasteboardTypes(in pb: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        guard let types = pb.types, !types.isEmpty else { return [] }
        let preferred: [NSPasteboard.PasteboardType] = [.png, .tiff, .pdf]
        let imageTypeIDs = Set(NSImage.imageTypes)
        var result: [NSPasteboard.PasteboardType] = []
        var seen = Set<NSPasteboard.PasteboardType>()
        for type in preferred where types.contains(type) {
            if seen.insert(type).inserted {
                result.append(type)
            }
        }
        for type in types where !seen.contains(type) {
            let isImage = imageTypeIDs.contains(type.rawValue)
                || (UTType(type.rawValue)?.conforms(to: .image) == true)
            if isImage, seen.insert(type).inserted {
                result.append(type)
            }
        }
        return result
    }

    nonisolated private static func exceedsImageDimensionLimit(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return false
        }
        let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return false
        }
        return width > Double(maxPastedImageDimension)
            || height > Double(maxPastedImageDimension)
            || width * height > Double(maxPastedImagePixels)
    }

    nonisolated private static func sanitizedDestinationName(for fileName: String) -> String {
        guard fileName.lowercased() == manifestFileName else {
            return fileName
        }
        let base = URL(fileURLWithPath: fileName)
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        return ext.isEmpty ? "\(stem)-copy" : "\(stem)-copy.\(ext)"
    }

    nonisolated private static func openUniqueDestination(for fileName: String, directory: URL) -> (fd: Int32, url: URL)? {
        let safeFileName = sanitizedDestinationName(for: fileName)
        let base = directory.appendingPathComponent(safeFileName)
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension

        for attempt in 0..<8 {
            let candidate: URL
            if attempt == 0 {
                candidate = base
            } else {
                let suffix = UUID().uuidString.prefix(5)
                let uniqueName = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
                candidate = directory.appendingPathComponent(uniqueName)
            }
            guard candidate.lastPathComponent.lowercased() != manifestFileName else {
                continue
            }
            let fd = Darwin.open(candidate.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            if fd >= 0 {
                return (fd, candidate)
            }
            if errno != EEXIST {
                return nil
            }
        }
        return nil
    }

    nonisolated private static func writeSecureUnique(data: Data, fileName: String, directory: URL) -> URL? {
        guard let destination = openUniqueDestination(for: fileName, directory: directory) else {
            return nil
        }
        let writeOK: Bool = data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return true }
            var remaining = rawBuffer.count
            var offset = 0
            while remaining > 0 {
                let written = Darwin.write(destination.fd, base.advanced(by: offset), remaining)
                if written > 0 {
                    offset += written
                    remaining -= written
                } else if written < 0 && errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
        let closeStatus = Darwin.close(destination.fd)
        guard writeOK, closeStatus == 0 else {
            Darwin.unlink(destination.url.path)
            return nil
        }
        return destination.url
    }

    nonisolated private static func readAll(fd: Int32, limit: Int) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = buffer.withUnsafeMutableBytes { raw in
                Darwin.read(fd, raw.baseAddress, raw.count)
            }
            if count > 0 {
                if data.count + count > limit {
                    return nil
                }
                data.append(contentsOf: buffer.prefix(count))
            } else if count == 0 {
                return data
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }
    }

    private func timestampString() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    private func load() {
        let fd = Darwin.open(manifestURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 {
            if errno == ENOENT {
                cleanOrphanedFiles()
            }
            return
        }
        defer { Darwin.close(fd) }
        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size >= 0,
              st.st_size <= Int64(Self.maxManifestBytes),
              let data = Self.readAll(fd: fd, limit: Self.maxManifestBytes),
              let decoded = try? JSONDecoder().decode([TrayItem].self, from: data) else {
            return
        }
        items = decoded.filter { Self.itemExistsOnDisk(atPath: $0.filePath) }
        if items.count != decoded.count {
            save()
        }
        cleanOrphanedFiles()
    }

    private func cleanOrphanedFiles() {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: trayDirectory,
            includingPropertiesForKeys: nil,
            options: []
        ) else {
            return
        }
        let canonicalTray = Self.canonicalURL(for: trayDirectory)
        var retainedPaths = Set<String>()
        retainedPaths.insert(Self.canonicalURL(for: manifestURL).path)
        retainedPaths.insert(Self.parentCanonicalURL(for: manifestURL).path)
        for item in items {
            retainedPaths.insert(Self.canonicalURL(for: item.url).path)
            retainedPaths.insert(Self.parentCanonicalURL(for: item.url).path)
        }

        for entry in entries {
            if entry.lastPathComponent.lowercased() == Self.manifestFileName {
                continue
            }
            let entryParentCanonical = Self.parentCanonicalURL(for: entry).path
            if retainedPaths.contains(entryParentCanonical) {
                continue
            }
            if Self.isSymbolicLink(atPath: entry.path) {
                Darwin.unlink(entry.path)
                continue
            }
            let entryCanonical = Self.canonicalURL(for: entry).path
            if retainedPaths.contains(entryCanonical) {
                continue
            }
            guard Self.isContained(entry, in: canonicalTray) else {
                continue
            }
            try? FileManager.default.removeItem(at: entry)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }
}
