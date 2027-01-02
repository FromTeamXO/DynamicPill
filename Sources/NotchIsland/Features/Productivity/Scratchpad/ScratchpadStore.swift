import AppKit
import Darwin
import Foundation

struct ScratchpadNote: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var body: String
    var isPinned: Bool
    var isMonospace: Bool
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "",
        body: String = "",
        isPinned: Bool = false,
        isMonospace: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.isPinned = isPinned
        self.isMonospace = isMonospace
        self.updatedAt = updatedAt
    }
}

@MainActor
final class ScratchpadStore: ObservableObject {
    static let maxNotes = 200
    static let maxBodyBytes = 200 * 1024
    static let maxTitleBytes = 512

    @Published private(set) var notes: [ScratchpadNote] = []
    @Published var selectedNoteID: UUID?

    let storageURL: URL
    private let saveDebounceSeconds: TimeInterval
    nonisolated(unsafe) private var saveTask: Task<Void, Never>?

    init(storageURL: URL? = nil, saveDebounceSeconds: TimeInterval = 0.25) {
        let resolvedURL: URL
        if let storageURL {
            resolvedURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            resolvedURL = appSupport
                .appendingPathComponent("NotchIsland/Scratchpad", isDirectory: true)
                .appendingPathComponent("notes.json")
        }
        self.storageURL = resolvedURL
        self.saveDebounceSeconds = max(0, saveDebounceSeconds)

        load()
        if notes.isEmpty {
            let welcome = ScratchpadNote(
                title: "Scratchpad",
                body: "",
                isPinned: false,
                isMonospace: false,
                updatedAt: Date()
            )
            notes = [welcome]
            selectedNoteID = welcome.id
        } else {
            selectedNoteID = sortedNotes.first?.id
        }
    }

    deinit {
        saveTask?.cancel()
    }

    // MARK: - Derived Views

    var sortedNotes: [ScratchpadNote] {
        notes.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    var selectedNote: ScratchpadNote? {
        guard let selectedNoteID else { return nil }
        return notes.first(where: { $0.id == selectedNoteID })
    }

    // MARK: - CRUD & Flags

    @discardableResult
    func createNote(title: String = "", body: String = "") -> ScratchpadNote {
        let note = ScratchpadNote(
            title: Self.clampUTF8(title, maxBytes: Self.maxTitleBytes),
            body: Self.clampUTF8(body, maxBytes: Self.maxBodyBytes),
            isPinned: false,
            isMonospace: false,
            updatedAt: Date()
        )
        notes.append(note)
        trimToLimit(preserving: note.id)
        selectedNoteID = note.id
        scheduleSave()
        return note
    }

    func updateNote(id: UUID, title: String? = nil, body: String? = nil) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        var changed = false

        if let title {
            let clampedTitle = Self.clampUTF8(title, maxBytes: Self.maxTitleBytes)
            if notes[index].title != clampedTitle {
                notes[index].title = clampedTitle
                changed = true
            }
        }
        if let body {
            let clampedBody = Self.clampUTF8(body, maxBytes: Self.maxBodyBytes)
            if notes[index].body != clampedBody {
                notes[index].body = clampedBody
                changed = true
            }
        }
        guard changed else { return }
        notes[index].updatedAt = Date()
        scheduleSave()
    }

    func deleteNote(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes.remove(at: index)
        if selectedNoteID == id {
            selectedNoteID = sortedNotes.first?.id
        }
        scheduleSave()
    }

    func togglePin(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
        scheduleSave()
    }

    func toggleMonospace(id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isMonospace.toggle()
        scheduleSave()
    }

    // MARK: - Text & Filename Helpers

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    static func charCount(_ text: String) -> Int {
        text.count
    }

    static func sanitizedFileName(for note: ScratchpadNote) -> String {
        let trimmedTitle = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSeed: String
        if !trimmedTitle.isEmpty {
            rawSeed = trimmedTitle
        } else {
            let firstLine = note.body
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? ""
            rawSeed = firstLine.isEmpty ? "Scratchpad Note" : firstLine
        }

        // Remove an existing .txt suffix before sanitizing so we never emit ".txt.txt".
        let withoutExt = rawSeed.lowercased().hasSuffix(".txt")
            ? String(rawSeed.dropLast(4))
            : rawSeed

        var sanitized = ""
        sanitized.reserveCapacity(min(withoutExt.count, 64))
        var lastWasSeparator = false

        for scalar in withoutExt.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F { continue }
            if scalar == "/" || scalar == "\\" || scalar == ":" || scalar == "*"
                || scalar == "?" || scalar == "\"" || scalar == "<" || scalar == ">" || scalar == "|"
            {
                if !sanitized.isEmpty && !lastWasSeparator {
                    sanitized.append("-")
                    lastWasSeparator = true
                }
                continue
            }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !sanitized.isEmpty && !lastWasSeparator {
                    sanitized.append(" ")
                    lastWasSeparator = true
                }
                continue
            }
            sanitized.append(Character(scalar))
            lastWasSeparator = false
            if sanitized.count >= 64 { break }
        }

        // Collapse leading/trailing dots, spaces, and hyphens to prevent traversal names ("..", ".").
        let trimSet = CharacterSet(charactersIn: ".-_ ").union(.whitespacesAndNewlines)
        var stem = sanitized.trimmingCharacters(in: trimSet)
        while stem.contains("..") {
            stem = stem.replacingOccurrences(of: "..", with: ".")
        }
        stem = stem.trimmingCharacters(in: trimSet)
        if stem.isEmpty {
            stem = "Scratchpad Note"
        }
        return "\(stem).txt"
    }

    // MARK: - Clipboard, Export & Tray Integration

    @discardableResult
    func copyToClipboard(id: UUID, pasteboard: NSPasteboard = .general) -> Bool {
        guard let note = notes.first(where: { $0.id == id }) else { return false }
        let content = note.body.isEmpty ? note.title : note.body
        pasteboard.clearContents()
        return pasteboard.setString(content, forType: .string)
    }

    func exportNoteToFileURL(id: UUID, in directory: URL) -> URL? {
        guard let note = notes.first(where: { $0.id == id }) else { return nil }
        let content: String
        if !note.title.isEmpty && !note.body.isEmpty {
            content = "\(note.title)\n\n\(note.body)"
        } else {
            content = note.body.isEmpty ? note.title : note.body
        }
        guard let data = content.data(using: .utf8) else { return nil }

        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return nil
        }

        let canonicalDir = directory.resolvingSymlinksInPath().standardizedFileURL
        let dirPrefix = canonicalDir.path.hasSuffix("/") ? canonicalDir.path : canonicalDir.path + "/"
        let baseName = Self.sanitizedFileName(for: note)
        let stem = URL(fileURLWithPath: baseName).deletingPathExtension().lastPathComponent
        let ext = URL(fileURLWithPath: baseName).pathExtension

        for attempt in 0..<12 {
            let fileName: String
            if attempt == 0 {
                fileName = baseName
            } else {
                let suffix = UUID().uuidString.prefix(6)
                fileName = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
            }
            let candidate = canonicalDir.appendingPathComponent(fileName, isDirectory: false)
            let resolvedCandidate = candidate.resolvingSymlinksInPath().standardizedFileURL
            guard resolvedCandidate.path.hasPrefix(dirPrefix) else {
                continue
            }

            let fd = Darwin.open(resolvedCandidate.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            if fd < 0 {
                if errno == EEXIST { continue }
                return nil
            }
            let wrote = Self.writeAll(data: data, to: fd)
            Darwin.close(fd)
            if wrote {
                return resolvedCandidate
            }
            Darwin.unlink(resolvedCandidate.path)
            return nil
        }
        return nil
    }

    @discardableResult
    func sendToFileTray(id: UUID, tray: DropTrayManager) -> Task<Void, Never>? {
        guard notes.contains(where: { $0.id == id }) else { return nil }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotchIsland-Scratchpad", isDirectory: true)
        guard let url = exportNoteToFileURL(id: id, in: tempDir) else { return nil }
        return tray.addFiles(urls: [url])
    }

    // MARK: - Persistence (Atomic 0600)

    func saveNow() {
        saveTask?.cancel()
        saveTask = nil

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(notes) else { return }
        _ = Self.writeAtomicSecure(data: data, to: storageURL)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        if saveDebounceSeconds <= 0 {
            saveNow()
            return
        }
        let delay = saveDebounceSeconds
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.saveNow()
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: storageURL) else {
            notes = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode([ScratchpadNote].self, from: data) else {
            notes = []
            return
        }
        notes = decoded.map { note in
            var copy = note
            copy.title = Self.clampUTF8(note.title, maxBytes: Self.maxTitleBytes)
            copy.body = Self.clampUTF8(note.body, maxBytes: Self.maxBodyBytes)
            return copy
        }
        trimToLimit(preserving: nil)
    }

    private func trimToLimit(preserving protectedID: UUID?) {
        while notes.count > Self.maxNotes {
            let candidates = notes.indices.filter { notes[$0].id != protectedID }
            guard !candidates.isEmpty else { break }

            // Evict oldest unpinned note first; fall back to oldest pinned only if all are pinned.
            let unpinned = candidates.filter { !notes[$0].isPinned }
            let pool = unpinned.isEmpty ? candidates : unpinned
            guard let victim = pool.min(by: { notes[$0].updatedAt < notes[$1].updatedAt }) else {
                break
            }
            notes.remove(at: victim)
        }
    }

    nonisolated private static func clampUTF8(_ text: String, maxBytes: Int) -> String {
        guard text.utf8.count > maxBytes else { return text }
        var used = 0
        var endIndex = text.startIndex
        for idx in text.indices {
            let next = text.index(after: idx)
            let chunkBytes = text[idx..<next].utf8.count
            if used + chunkBytes > maxBytes { break }
            used += chunkBytes
            endIndex = next
        }
        return String(text[..<endIndex])
    }

    nonisolated private static func writeAtomicSecure(data: Data, to destination: URL) -> Bool {
        let fm = FileManager.default
        let directory = destination.deletingLastPathComponent()
        do {
            try fm.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            return false
        }

        let tempURL = directory.appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = Darwin.open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }

        let wrote = writeAll(data: data, to: fd)
        let closed = Darwin.close(fd) == 0
        guard wrote && closed else {
            Darwin.unlink(tempURL.path)
            return false
        }

        if Darwin.rename(tempURL.path, destination.path) != 0 {
            Darwin.unlink(tempURL.path)
            return false
        }
        return true
    }

    nonisolated private static func writeAll(data: Data, to fd: Int32) -> Bool {
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return true }
            var remaining = rawBuffer.count
            var offset = 0
            while remaining > 0 {
                let written = Darwin.write(fd, base.advanced(by: offset), remaining)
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
    }
}
