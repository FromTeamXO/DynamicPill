import AppKit
import Darwin
import Foundation
import Testing
@testable import NotchIsland

@MainActor
struct DropTraySecurityTests {
    private func makeTempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("DropTraySecurityTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func writeManifest(_ items: [TrayItem], in trayDir: URL) throws {
        try FileManager.default.createDirectory(at: trayDir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(items)
        try data.write(to: trayDir.appendingPathComponent("tray_items.json"), options: .atomic)
    }

    @Test func pathPrefixCollisionAndTraversalAreNotContained() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let evilDir = root.appendingPathComponent("Tray-evil", isDirectory: true)
        try FileManager.default.createDirectory(at: trayDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: evilDir, withIntermediateDirectories: true)

        let evilFile = evilDir.appendingPathComponent("secret.txt")
        let insideFile = trayDir.appendingPathComponent("inside.txt")
        try Data("secret".utf8).write(to: evilFile)
        try Data("inside".utf8).write(to: insideFile)

        let traversalURL = trayDir.appendingPathComponent("../Tray-evil/secret.txt")
        #expect(!DropTrayManager.isContained(evilFile, in: trayDir))
        #expect(!DropTrayManager.isContained(traversalURL, in: trayDir))
        #expect(!DropTrayManager.isContained(trayDir, in: trayDir))
        #expect(DropTrayManager.isContained(insideFile, in: trayDir))

        let evilItem = TrayItem(id: UUID(), fileName: "secret.txt", filePath: evilFile.path, addedAt: Date())
        let traversalItem = TrayItem(id: UUID(), fileName: "secret.txt", filePath: traversalURL.path, addedAt: Date())
        try writeManifest([evilItem, traversalItem], in: trayDir)

        let tray = DropTrayManager(directory: trayDir)
        #expect(tray.items.count == 2)
        tray.remove(evilItem)
        #expect(FileManager.default.fileExists(atPath: evilFile.path))

        tray.clearAll()
        #expect(tray.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: evilFile.path))
    }

    @Test func symlinkOutsideTrayIsNeverDeletedAndSymlinkDropIsRejected() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let outsideDir = root.appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createDirectory(at: trayDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)

        let outsideFile = outsideDir.appendingPathComponent("secret.txt")
        try Data("keep-me".utf8).write(to: outsideFile)

        let outsideLink = outsideDir.appendingPathComponent("dropped-link.txt")
        try FileManager.default.createSymbolicLink(at: outsideLink, withDestinationURL: outsideFile)

        let trayLink = trayDir.appendingPathComponent("escape.txt")
        try FileManager.default.createSymbolicLink(at: trayLink, withDestinationURL: outsideFile)

        let linkedDir = outsideDir.appendingPathComponent("dir-link")
        try FileManager.default.createDirectory(at: outsideDir.appendingPathComponent("real-dir"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkedDir, withDestinationURL: outsideDir.appendingPathComponent("real-dir"))

        let symlinkItem = TrayItem(id: UUID(), fileName: "escape.txt", filePath: trayLink.path, addedAt: Date())
        try writeManifest([symlinkItem], in: trayDir)

        let tray = DropTrayManager(directory: trayDir)
        #expect(tray.items == [symlinkItem])

        tray.remove(symlinkItem)
        #expect(FileManager.default.fileExists(atPath: outsideFile.path))
        #expect(try Data(contentsOf: outsideFile) == Data("keep-me".utf8))
        var linkStat = stat()
        #expect(Darwin.lstat(trayLink.path, &linkStat) == 0)

        try writeManifest([symlinkItem], in: trayDir)
        let trayReloaded = DropTrayManager(directory: trayDir)
        #expect(trayReloaded.items == [symlinkItem])
        trayReloaded.clearAll()
        #expect(FileManager.default.fileExists(atPath: outsideFile.path))
        #expect(try Data(contentsOf: outsideFile) == Data("keep-me".utf8))
        #expect(Darwin.lstat(trayLink.path, &linkStat) == 0)

        await trayReloaded.addFiles(urls: [outsideLink, linkedDir]).value
        #expect(trayReloaded.items.isEmpty)
        #expect(trayReloaded.notice != nil)
    }

    @Test func specialFileFifoDropIsRejected() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let fifoURL = root.appendingPathComponent("pipe.fifo")
        #expect(Darwin.mkfifo(fifoURL.path, 0o600) == 0)

        let tray = DropTrayManager(directory: trayDir)
        await tray.addFiles(urls: [fifoURL]).value
        #expect(tray.items.isEmpty)
        #expect(tray.notice != nil)
    }

    @Test func dotfileDropIsRejectedWhileHiddenParentIsAllowed() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let dotfile = root.appendingPathComponent(".env")
        try Data("TOKEN=secret".utf8).write(to: dotfile)

        let tray = DropTrayManager(directory: trayDir)
        await tray.addFiles(urls: [dotfile]).value
        #expect(tray.items.isEmpty)
        #expect(tray.notice != nil)
        #expect(!FileManager.default.fileExists(atPath: trayDir.appendingPathComponent(".env").path))

        let hiddenParent = root.appendingPathComponent(".parent", isDirectory: true)
        try FileManager.default.createDirectory(at: hiddenParent, withIntermediateDirectories: true)
        let normalFile = hiddenParent.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: normalFile)

        await tray.addFiles(urls: [normalFile]).value
        #expect(tray.items.map(\.fileName) == ["notes.txt"])
        #expect(try Data(contentsOf: tray.items[0].url) == Data("hello".utf8))
    }

    @Test func clipboardCapsRejectOversizedTextAndImageWithNotice() throws {
        let root = try makeTempRoot()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let tray = DropTrayManager(directory: trayDir)

        let oversizedText = String(repeating: "a", count: DropTrayManager.maxPastedTextBytes + 1)
        board.clearContents()
        #expect(board.setString(oversizedText, forType: .string))
        tray.pasteFromClipboard(board)
        #expect(tray.items.isEmpty)
        #expect(tray.notice != nil)

        let oversizedPNG = Data(count: DropTrayManager.maxPastedImageBytes + 1)
        board.clearContents()
        #expect(board.setData(oversizedPNG, forType: .png))
        tray.pasteFromClipboard(board)
        #expect(tray.items.isEmpty)
        #expect(tray.notice != nil)

        let entries = try FileManager.default.contentsOfDirectory(at: trayDir, includingPropertiesForKeys: nil)
        #expect(entries.isEmpty)
    }

    @Test func startupOrphanCleanupRemovesUnreferencedEntriesOnly() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let outsideDir = root.appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createDirectory(at: trayDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)

        let keptFile = trayDir.appendingPathComponent("kept.txt")
        let orphanFile = trayDir.appendingPathComponent("orphan.txt")
        let hiddenOrphan = trayDir.appendingPathComponent(".orphan")
        let orphanDir = trayDir.appendingPathComponent("orphan-dir", isDirectory: true)
        let outsideTarget = outsideDir.appendingPathComponent("target.txt")
        let orphanLink = trayDir.appendingPathComponent("orphan-link")

        try Data("kept".utf8).write(to: keptFile)
        try Data("orphan".utf8).write(to: orphanFile)
        try Data("hidden".utf8).write(to: hiddenOrphan)
        try FileManager.default.createDirectory(at: orphanDir, withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: orphanDir.appendingPathComponent("nested.txt"))
        try Data("outside".utf8).write(to: outsideTarget)
        try FileManager.default.createSymbolicLink(at: orphanLink, withDestinationURL: outsideTarget)

        let keptItem = TrayItem(id: UUID(), fileName: "kept.txt", filePath: keptFile.path, addedAt: Date())
        try writeManifest([keptItem], in: trayDir)

        let tray = DropTrayManager(directory: trayDir)
        #expect(tray.items == [keptItem])
        #expect(FileManager.default.fileExists(atPath: trayDir.appendingPathComponent("tray_items.json").path))
        #expect(FileManager.default.fileExists(atPath: keptFile.path))
        #expect(!FileManager.default.fileExists(atPath: orphanFile.path))
        #expect(!FileManager.default.fileExists(atPath: hiddenOrphan.path))
        #expect(!FileManager.default.fileExists(atPath: orphanDir.path))
        var st = stat()
        #expect(Darwin.lstat(orphanLink.path, &st) != 0)
        #expect(FileManager.default.fileExists(atPath: outsideTarget.path))
        #expect(try Data(contentsOf: outsideTarget) == Data("outside".utf8))

        let noManifestDir = root.appendingPathComponent("NoManifestTray", isDirectory: true)
        try FileManager.default.createDirectory(at: noManifestDir, withIntermediateDirectories: true)
        let staleFile = noManifestDir.appendingPathComponent("stale.txt")
        try Data("stale".utf8).write(to: staleFile)
        _ = DropTrayManager(directory: noManifestDir)
        #expect(!FileManager.default.fileExists(atPath: staleFile.path))
    }

    @Test func regularFileDropAndPasteStillWork() async throws {
        let root = try makeTempRoot()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let sourceFile = root.appendingPathComponent("report.txt")
        try Data("report-body".utf8).write(to: sourceFile)

        let tray = DropTrayManager(directory: trayDir)
        await tray.addFiles(urls: [sourceFile]).value
        #expect(tray.items.count == 1)
        let copiedItem = try #require(tray.items.first)
        #expect(copiedItem.filePath != sourceFile.path)
        #expect(DropTrayManager.isContained(copiedItem.url, in: trayDir))
        #expect(try Data(contentsOf: copiedItem.url) == Data("report-body".utf8))

        tray.remove(copiedItem)
        #expect(!FileManager.default.fileExists(atPath: copiedItem.filePath))
        #expect(FileManager.default.fileExists(atPath: sourceFile.path))

        board.clearContents()
        #expect(board.setString("clipboard-note", forType: .string))
        tray.pasteFromClipboard(board)
        #expect(tray.items.count == 1)
        let pastedItem = try #require(tray.items.first)
        #expect(try Data(contentsOf: pastedItem.url) == Data("clipboard-note".utf8))

        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        board.clearContents()
        #expect(board.writeObjects([image]))
        tray.pasteFromClipboard(board)
        #expect(tray.items.count == 2)
        let pastedImage = try #require(tray.items.first)
        #expect(pastedImage.url.pathExtension == "png")
        #expect(FileManager.default.fileExists(atPath: pastedImage.filePath))
    }

    @Test func droppingManifestNameDoesNotOverwriteManifest() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let sourceDir = root.appendingPathComponent("Source", isDirectory: true)
        let upperDir = root.appendingPathComponent("Upper", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: upperDir, withIntermediateDirectories: true)

        let fakeTarget = root.appendingPathComponent("victim.txt")
        try Data("do-not-delete".utf8).write(to: fakeTarget)
        let forgedItems = [TrayItem(id: UUID(), fileName: "victim.txt", filePath: fakeTarget.path, addedAt: Date())]
        let forgedPayload = try JSONEncoder().encode(forgedItems)

        let droppedManifest = sourceDir.appendingPathComponent("tray_items.json")
        try forgedPayload.write(to: droppedManifest)
        let upperManifest = upperDir.appendingPathComponent("TRAY_ITEMS.JSON")
        try forgedPayload.write(to: upperManifest)

        let tray = DropTrayManager(directory: trayDir)
        await tray.addFiles(urls: [droppedManifest, upperManifest]).value
        #expect(tray.items.count == 2)
        for item in tray.items {
            #expect(item.url.lastPathComponent.lowercased() != DropTrayManager.manifestFileName)
            #expect(try Data(contentsOf: item.url) == forgedPayload)
        }

        let manifestData = try Data(contentsOf: trayDir.appendingPathComponent(DropTrayManager.manifestFileName))
        let persisted = try JSONDecoder().decode([TrayItem].self, from: manifestData)
        #expect(persisted == tray.items)
        #expect(!persisted.contains(where: { $0.filePath == fakeTarget.path }))
    }

    @Test func symlinkedAndOversizedManifestAreIgnoredByLoad() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let outsideDir = root.appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        let outsideFile = outsideDir.appendingPathComponent("real.txt")
        try Data("keep".utf8).write(to: outsideFile)
        let outsideItem = TrayItem(id: UUID(), fileName: "real.txt", filePath: outsideFile.path, addedAt: Date())
        let outsideManifest = outsideDir.appendingPathComponent("manifest.json")
        try JSONEncoder().encode([outsideItem]).write(to: outsideManifest)

        let symlinkTrayDir = root.appendingPathComponent("SymlinkTray", isDirectory: true)
        try FileManager.default.createDirectory(at: symlinkTrayDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: symlinkTrayDir.appendingPathComponent(DropTrayManager.manifestFileName),
            withDestinationURL: outsideManifest
        )

        let symlinkTray = DropTrayManager(directory: symlinkTrayDir)
        #expect(symlinkTray.items.isEmpty)
        #expect(FileManager.default.fileExists(atPath: outsideFile.path))

        let oversizedTrayDir = root.appendingPathComponent("OversizedTray", isDirectory: true)
        try FileManager.default.createDirectory(at: oversizedTrayDir, withIntermediateDirectories: true)
        let oversizedData = Data(repeating: 0x20, count: DropTrayManager.maxManifestBytes + 1)
        try oversizedData.write(to: oversizedTrayDir.appendingPathComponent(DropTrayManager.manifestFileName))

        let oversizedTray = DropTrayManager(directory: oversizedTrayDir)
        #expect(oversizedTray.items.isEmpty)
    }

    @Test func oversizedTiffAndExcessiveImageDimensionsAreRejectedBeforeDecode() throws {
        let root = try makeTempRoot()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let tray = DropTrayManager(directory: trayDir)

        let oversizedTIFF = Data(count: DropTrayManager.maxPastedImageBytes + 1)
        board.clearContents()
        #expect(board.setData(oversizedTIFF, forType: .tiff))
        tray.pasteFromClipboard(board)
        #expect(tray.items.isEmpty)
        #expect(tray.notice == "Pasted image exceeds 25 MB limit")

        let wideRep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: DropTrayManager.maxPastedImageDimension + 1,
            pixelsHigh: 1,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let widePNG = try #require(wideRep.representation(using: .png, properties: [:]))
        #expect(widePNG.count <= DropTrayManager.maxPastedImageBytes)
        board.clearContents()
        #expect(board.setData(widePNG, forType: .png))
        tray.pasteFromClipboard(board)
        #expect(tray.items.isEmpty)
        #expect(tray.notice == "Pasted image dimensions exceed limit")

        let entries = try FileManager.default.contentsOfDirectory(at: trayDir, includingPropertiesForKeys: nil)
        #expect(entries.isEmpty)
    }

    @Test func pastedTextAndPNGFilesUse0600PermissionsAndPosixTimestamp() throws {
        let root = try makeTempRoot()
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            try? FileManager.default.removeItem(at: root)
        }

        let trayDir = root.appendingPathComponent("Tray", isDirectory: true)
        let tray = DropTrayManager(directory: trayDir)

        board.clearContents()
        #expect(board.setString("private-note", forType: .string))
        tray.pasteFromClipboard(board)
        let textItem = try #require(tray.items.first)
        var textStat = stat()
        #expect(Darwin.lstat(textItem.filePath, &textStat) == 0)
        #expect((textStat.st_mode & 0o777) == 0o600)
        #expect(textItem.fileName.range(of: #"^Clip-\d{8}-\d{6}(-[A-Z0-9]+)?\.txt$"#, options: .regularExpression) != nil)

        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.blue.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        board.clearContents()
        #expect(board.writeObjects([image]))
        tray.pasteFromClipboard(board)
        let imageItem = try #require(tray.items.first)
        var imageStat = stat()
        #expect(Darwin.lstat(imageItem.filePath, &imageStat) == 0)
        #expect((imageStat.st_mode & 0o777) == 0o600)
        #expect(imageItem.fileName.range(of: #"^Pasted-\d{8}-\d{6}(-[A-Z0-9]+)?\.png$"#, options: .regularExpression) != nil)
    }

    @Test func airDropReceiptsRejectsSymlinkAndRegularFile() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let realDir = root.appendingPathComponent("RealDownloads", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        let symlinkDir = root.appendingPathComponent("SymlinkDownloads")
        try FileManager.default.createSymbolicLink(at: symlinkDir, withDestinationURL: realDir)
        let regularFile = root.appendingPathComponent("not-a-dir.txt")
        try Data("x".utf8).write(to: regularFile)

        let symlinkReceipts = AirDropReceipts()
        symlinkReceipts.start(in: symlinkDir)
        #expect(!symlinkReceipts.enabled)
        #expect(symlinkReceipts.unavailable)

        let fileReceipts = AirDropReceipts()
        fileReceipts.start(in: regularFile)
        #expect(!fileReceipts.enabled)
        #expect(fileReceipts.unavailable)
    }
}
