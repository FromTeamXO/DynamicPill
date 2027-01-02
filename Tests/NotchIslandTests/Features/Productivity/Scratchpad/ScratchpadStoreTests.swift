import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 1 — ScratchpadStore")
@MainActor
struct ScratchpadStoreTests {
    @Test("CRUD, pin-first sorting, text counts, and 0600 JSON persistence")
    func crudSortingAndPersistence() throws {
        let dir = try makeTempDirectory(prefix: "scratchpad")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("notes.json")

        let store = ScratchpadStore(storageURL: storeURL, saveDebounceSeconds: 0)
        #expect(store.notes.count == 1)

        let first = store.createNote(title: "Alpha", body: "One two   three\nfour")
        #expect(ScratchpadStore.wordCount(first.body) == 4)
        #expect(ScratchpadStore.charCount(first.body) == first.body.count)

        store.togglePin(id: first.id)
        let second = store.createNote(title: "Beta", body: "Newest unpinned")
        store.updateNote(id: second.id, body: "Updated body")
        store.saveNow()

        #expect(store.sortedNotes.first?.id == first.id)
        #expect(try posixPermissions(at: storeURL) == 0o600)

        let reloaded = ScratchpadStore(storageURL: storeURL, saveDebounceSeconds: 0)
        #expect(reloaded.notes.count == 3)
        #expect(reloaded.sortedNotes.first?.title == "Alpha")
        #expect(reloaded.sortedNotes.first?.isPinned == true)

        reloaded.deleteNote(id: first.id)
        reloaded.saveNow()
        #expect(reloaded.notes.count == 2)
    }

    @Test("sanitizedFileName neutralizes traversal and invalid characters")
    func sanitizedFileNameSafety() {
        let traversal = ScratchpadNote(title: "../../etc/passwd:secret*.txt")
        let name = ScratchpadStore.sanitizedFileName(for: traversal)
        #expect(!name.contains("/"))
        #expect(!name.contains("\\"))
        #expect(!name.contains(".."))
        #expect(!name.hasSuffix(".txt.txt"))
        #expect(name.hasSuffix(".txt"))

        let blank = ScratchpadNote(title: "   ", body: "\n  ")
        #expect(ScratchpadStore.sanitizedFileName(for: blank) == "Scratchpad Note.txt")
    }

    @Test("exportNoteToFileURL writes 0600 contained txt and copies to isolated pasteboard")
    func exportAndClipboard() throws {
        let dir = try makeTempDirectory(prefix: "scratchpad-export")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ScratchpadStore(storageURL: dir.appendingPathComponent("notes.json"), saveDebounceSeconds: 0)
        let exportDir = dir.appendingPathComponent("exports", isDirectory: true)

        let note = store.createNote(title: "Sprint/Notes", body: "Ship cleanly")
        let exported1 = try #require(store.exportNoteToFileURL(id: note.id, in: exportDir))
        let exported2 = try #require(store.exportNoteToFileURL(id: note.id, in: exportDir))

        let canonicalExportDir = exportDir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        #expect(exported1.path.hasPrefix(canonicalExportDir))
        #expect(exported2.path.hasPrefix(canonicalExportDir))
        #expect(exported1 != exported2)
        #expect(exported1.pathExtension == "txt")
        #expect(try posixPermissions(at: exported1) == 0o600)
        #expect(try String(contentsOf: exported1, encoding: .utf8) == "Sprint/Notes\n\nShip cleanly")

        let pasteboardName = NSPasteboard.Name("dp.test.\(UUID().uuidString)")
        let pasteboard = NSPasteboard(name: pasteboardName)
        defer { pasteboard.releaseGlobally() }
        let copied = store.copyToClipboard(id: note.id, pasteboard: pasteboard)
        #expect(copied == true)
        #expect(pasteboard.string(forType: .string) == "Ship cleanly")
    }
}
