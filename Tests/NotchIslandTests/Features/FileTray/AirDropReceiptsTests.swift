import Foundation
import Testing
@testable import NotchIsland

@Suite("AirDropReceipts")
@MainActor
struct AirDropReceiptsTests {
    @Test("AirDropReceipts.isRegularDownload skips dotfiles and in-progress downloads")
    func regularDownloadFiltering() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("m3-dl-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let names = [
            "report.pdf",
            "archive.download",
            "video.crdownload",
            "bundle.part",
            "cache.tmp",
            ".hidden.pdf",
        ]
        for name in names {
            try Data("test".utf8).write(to: dir.appendingPathComponent(name))
        }

        #expect(AirDropReceipts.isRegularDownload(dir.appendingPathComponent("report.pdf")) == true)
        #expect(AirDropReceipts.isRegularDownload(dir.appendingPathComponent("archive.download")) == false)
        #expect(AirDropReceipts.isRegularDownload(dir.appendingPathComponent("video.crdownload")) == false)
        #expect(AirDropReceipts.isRegularDownload(dir.appendingPathComponent("bundle.part")) == false)
        #expect(AirDropReceipts.isRegularDownload(dir.appendingPathComponent("cache.tmp")) == false)
        #expect(AirDropReceipts.isRegularDownload(dir.appendingPathComponent(".hidden.pdf")) == false)
    }
}
