import AppKit
import Combine
import Foundation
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
        self.manifestURL = dir.appendingPathComponent("tray_items.json")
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
            let batch = await Task.detached(priority: .userInitiated) {
                sources.compactMap { url -> TrayItem? in
                    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                    let stored = Self.persistCopyIfAppropriate(from: url, directory: directory, limit: limit)
                    return TrayItem(id: UUID(), fileName: url.lastPathComponent, filePath: stored.path, addedAt: Date())
                }
            }.value
            for url in sources { pending.remove(url.path) }
            if !batch.isEmpty {
                items.insert(contentsOf: batch, at: 0)
                save()
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
            }
            if batch.count != sources.count { notify("Some files were unavailable") }
        }
    }

    func pasteFromClipboard(_ pb: NSPasteboard = .general) {
        notify(nil)
        let urls = Self.files(in: pb)
        if !urls.isEmpty {
            addFiles(urls: urls)
            return
        }
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let name = "Pasted-\(timestampString()).png"
            let dest = Self.uniqueDestinationURL(for: name, directory: trayDirectory)
            if (try? png.write(to: dest)) != nil {
                items.insert(TrayItem(id: UUID(), fileName: dest.lastPathComponent, filePath: dest.path, addedAt: Date()), at: 0)
                save()
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                return
            }
        }
        if let text = pb.string(forType: .string), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let name = "Clip-\(timestampString()).txt"
            let dest = Self.uniqueDestinationURL(for: name, directory: trayDirectory)
            if (try? text.write(to: dest, atomically: true, encoding: .utf8)) != nil {
                items.insert(TrayItem(id: UUID(), fileName: dest.lastPathComponent, filePath: dest.path, addedAt: Date()), at: 0)
                save()
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                return
            }
        }
        notify("Copy a file, image or text first")
    }

    func remove(_ item: TrayItem) {
        items.removeAll { $0.id == item.id }
        if item.filePath.hasPrefix(trayDirectory.path + "/") {
            try? FileManager.default.removeItem(at: item.url)
        }
        save()
    }

    func clearAll() {
        for item in items where item.filePath.hasPrefix(trayDirectory.path + "/") {
            try? FileManager.default.removeItem(at: item.url)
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

    nonisolated private static func persistCopyIfAppropriate(from sourceURL: URL, directory: URL, limit: Int64) -> URL {
        let attrs = try? FileManager.default.attributesOfItem(atPath: sourceURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let isDir = (attrs?[.type] as? FileAttributeType) == .typeDirectory

        guard !isDir, size <= limit else {
            return sourceURL
        }

        let dest = uniqueDestinationURL(for: sourceURL.lastPathComponent, directory: directory)
        do {
            try FileManager.default.copyItem(at: sourceURL, to: dest)
            return dest
        } catch {
            return sourceURL
        }
    }

    nonisolated private static func uniqueDestinationURL(for fileName: String, directory: URL) -> URL {
        let base = directory.appendingPathComponent(fileName)
        if !FileManager.default.fileExists(atPath: base.path) {
            return base
        }
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        let suffix = UUID().uuidString.prefix(5)
        let uniqueName = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
        return directory.appendingPathComponent(uniqueName)
    }

    private func timestampString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        return formatter.string(from: Date())
    }

    private func load() {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([TrayItem].self, from: data) else {
            return
        }
        items = decoded.filter { FileManager.default.fileExists(atPath: $0.filePath) }
        if items.count != decoded.count {
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }
}
