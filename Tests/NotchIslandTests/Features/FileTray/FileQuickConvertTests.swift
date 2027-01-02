import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import NotchIsland

@Suite("FileQuickConvert")
@MainActor
struct FileQuickConvertTests {
    @Test("FileQuickConvert rejects unsafe archive listings and allows normal nested paths")
    func archiveListingSafety() {
        #expect(FileQuickConvert.isArchiveListingSafe(["folder/file.txt", "a/b/c.png"]) == true)
        #expect(FileQuickConvert.isArchiveListingSafe(["/abs/path"]) == false)
        #expect(FileQuickConvert.isArchiveListingSafe(["../escape"]) == false)
        #expect(FileQuickConvert.isArchiveListingSafe(["foo/../../bar"]) == false)
        #expect(FileQuickConvert.isArchiveListingSafe(["\\windows\\root"]) == false)
    }

    @Test("FileQuickConvert converts PNG to JPEG inside outputDir")
    func convertImagePNGToJPEG() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("m3-convert-\(UUID().uuidString)", isDirectory: true)
        let outputDir = tempDir.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let width = 8
        let height = 8
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            Issue.record("Failed to create CGContext")
            return
        }
        ctx.setFillColor(CGColor(red: 0.2, green: 0.7, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(ctx.makeImage())

        let pngURL = tempDir.appendingPathComponent("sample.png")
        let dest = try #require(CGImageDestinationCreateWithURL(
            pngURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(dest, image, nil)
        #expect(CGImageDestinationFinalize(dest))

        let jpgURL = try await FileQuickConvert.convertImage(at: pngURL, to: .jpeg, in: outputDir)
        #expect(jpgURL.pathExtension.lowercased() == "jpg")
        #expect(FileManager.default.fileExists(atPath: jpgURL.path))
        #expect(jpgURL.path.hasPrefix(outputDir.resolvingSymlinksInPath().path)
            || jpgURL.resolvingSymlinksInPath().path.hasPrefix(outputDir.resolvingSymlinksInPath().path))
        let attrs = try FileManager.default.attributesOfItem(atPath: jpgURL.path)
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        #expect(size > 0)
    }
}
