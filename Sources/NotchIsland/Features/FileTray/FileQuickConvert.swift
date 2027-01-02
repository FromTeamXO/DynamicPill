import AVFoundation
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum QuickImageFormat: String, CaseIterable, Identifiable, Sendable {
    case png
    case jpeg
    case heic
    case tiff
    case pdf

    var id: String { rawValue }

    var title: String {
        switch self {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        case .pdf: return "PDF"
        }
    }

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .tiff: return "tiff"
        case .pdf: return "pdf"
        }
    }

    var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .tiff: return .tiff
        case .pdf: return .pdf
        }
    }
}

enum FileQuickConvertError: LocalizedError, Sendable {
    case invalidSource
    case exceedsLimit(String)
    case decodeFailed
    case encodeFailed
    case unsafeArchive(String)
    case processFailed(String)
    case containmentViolation

    var errorDescription: String? {
        switch self {
        case .invalidSource:
            return "Source file is unavailable or unsupported."
        case .exceedsLimit(let detail):
            return detail
        case .decodeFailed:
            return "Could not decode image data."
        case .encodeFailed:
            return "Could not encode output file."
        case .unsafeArchive(let detail):
            return "Archive rejected for safety: \(detail)"
        case .processFailed(let detail):
            return "Conversion failed: \(detail)"
        case .containmentViolation:
            return "Output path escaped target directory."
        }
    }
}

enum FileQuickConvert {
    static let maxSourceImageBytes: Int64 = 50 * 1024 * 1024
    static let maxVideoBytes: Int64 = 250 * 1024 * 1024
    static let maxArchiveEntries: Int = 5_000

    static func convertImage(
        at sourceURL: URL,
        to format: QuickImageFormat,
        in outputDir: URL
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try validateRegularSource(sourceURL, maxBytes: maxSourceImageBytes)
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

            guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
                  CGImageSourceGetCount(source) > 0 else {
                throw FileQuickConvertError.decodeFailed
            }

            if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                let width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
                let height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
                if width > Double(DropTrayManager.maxPastedImageDimension)
                    || height > Double(DropTrayManager.maxPastedImageDimension)
                    || width * height > Double(DropTrayManager.maxPastedImagePixels) {
                    throw FileQuickConvertError.exceedsLimit("Image dimensions exceed safety limit.")
                }
            }

            guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw FileQuickConvertError.decodeFailed
            }

            let stem = sourceURL.deletingPathExtension().lastPathComponent
            let destURL = try uniqueOutputURL(stem: stem, ext: format.fileExtension, in: outputDir)
            let fd = Darwin.open(destURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else {
                throw FileQuickConvertError.encodeFailed
            }
            Darwin.close(fd)

            do {
                if format == .pdf {
                    var mediaBox = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
                    guard let consumer = CGDataConsumer(url: destURL as CFURL),
                          let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
                        throw FileQuickConvertError.encodeFailed
                    }
                    ctx.beginPDFPage(nil)
                    ctx.draw(cgImage, in: mediaBox)
                    ctx.endPDFPage()
                    ctx.closePDF()
                } else {
                    guard let destination = CGImageDestinationCreateWithURL(
                        destURL as CFURL,
                        format.utType.identifier as CFString,
                        1,
                        nil
                    ) else {
                        throw FileQuickConvertError.encodeFailed
                    }
                    let options: [CFString: Any] = format == .jpeg
                        ? [kCGImageDestinationLossyCompressionQuality: 0.9]
                        : [:]
                    CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
                    guard CGImageDestinationFinalize(destination) else {
                        throw FileQuickConvertError.encodeFailed
                    }
                }
                guard DropTrayManager.isContained(destURL, in: outputDir) else {
                    throw FileQuickConvertError.containmentViolation
                }
                return destURL
            } catch {
                Darwin.unlink(destURL.path)
                throw error
            }
        }.value
    }

    static func videoToGIF(
        at sourceURL: URL,
        in outputDir: URL,
        maxWidth: CGFloat = 480,
        fps: Double = 8,
        maxFrames: Int = 48
    ) async throws -> URL {
        try validateRegularSource(sourceURL, maxBytes: maxVideoBytes)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let asset = AVURLAsset(url: sourceURL)
        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds.isFinite, totalSeconds > 0 else {
            throw FileQuickConvertError.invalidSource
        }

        let safeFPS = min(max(fps, 1), 15)
        let safeMaxFrames = min(max(maxFrames, 1), 90)
        let frameCount = min(safeMaxFrames, max(1, Int((totalSeconds * safeFPS).rounded(.down))))
        let step = totalSeconds / Double(frameCount)
        let frameDelay = max(0.05, step)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: min(max(maxWidth, 120), 960), height: min(max(maxWidth, 120), 960))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.25, preferredTimescale: 600)

        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let destURL = try uniqueOutputURL(stem: stem, ext: "gif", in: outputDir)
        let fd = Darwin.open(destURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            throw FileQuickConvertError.encodeFailed
        }
        Darwin.close(fd)

        guard let destination = CGImageDestinationCreateWithURL(
            destURL as CFURL,
            UTType.gif.identifier as CFString,
            frameCount,
            nil
        ) else {
            Darwin.unlink(destURL.path)
            throw FileQuickConvertError.encodeFailed
        }

        let fileProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)

        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frameDelay]
        ]

        var added = 0
        for index in 0..<frameCount {
            let time = CMTime(seconds: Double(index) * step, preferredTimescale: 600)
            if let (cgImage, _) = try? await generator.image(at: time) {
                CGImageDestinationAddImage(destination, cgImage, frameProperties as CFDictionary)
                added += 1
            }
        }

        guard added > 0, CGImageDestinationFinalize(destination) else {
            Darwin.unlink(destURL.path)
            throw FileQuickConvertError.encodeFailed
        }
        return destURL
    }

    static func zip(url: URL, in outputDir: URL) async throws -> URL {
        try validateNonSymlinkSource(url)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let stem = url.deletingPathExtension().lastPathComponent
        let destURL = try uniqueOutputURL(stem: stem, ext: "zip", in: outputDir)
        let result = try await ProcessRunner.runAsync(
            "/usr/bin/ditto",
            arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, destURL.path],
            timeout: 30,
            maxOutputBytes: 1 * 1024 * 1024
        )
        guard result.exitCode == 0 else {
            Darwin.unlink(destURL.path)
            let msg = String(decoding: result.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw FileQuickConvertError.processFailed(msg.isEmpty ? "exit \(result.exitCode)" : msg)
        }
        return destURL
    }

    static func unzip(url: URL, in outputDir: URL) async throws -> URL {
        try validateRegularSource(url, maxBytes: maxVideoBytes)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let listing = try await ProcessRunner.runAsync(
            "/usr/bin/zipinfo",
            arguments: ["-1", url.path],
            timeout: 15,
            maxOutputBytes: 2 * 1024 * 1024
        )
        guard listing.exitCode == 0 else {
            throw FileQuickConvertError.unsafeArchive("Could not inspect archive contents.")
        }
        let entries = String(decoding: listing.stdout, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        guard isArchiveListingSafe(entries) else {
            throw FileQuickConvertError.unsafeArchive("Contains absolute path, traversal, or too many entries.")
        }

        let stem = url.deletingPathExtension().lastPathComponent
        let destDir = try uniqueOutputDirectory(stem: stem, in: outputDir)
        let result = try await ProcessRunner.runAsync(
            "/usr/bin/ditto",
            arguments: ["-x", "-k", url.path, destDir.path],
            timeout: 30,
            maxOutputBytes: 1 * 1024 * 1024
        )
        guard result.exitCode == 0 else {
            try? FileManager.default.removeItem(at: destDir)
            let msg = String(decoding: result.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw FileQuickConvertError.processFailed(msg.isEmpty ? "exit \(result.exitCode)" : msg)
        }
        return destDir
    }

    static func isArchiveListingSafe(_ entries: [String]) -> Bool {
        guard entries.count <= maxArchiveEntries else { return false }
        for entry in entries {
            let trimmed = entry.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("/") || trimmed.hasPrefix("\\") {
                return false
            }
            let components = trimmed.split(separator: "/").map(String.init)
            if components.contains("..") {
                return false
            }
        }
        return true
    }

    private static func validateNonSymlinkSource(_ url: URL) throws {
        var st = stat()
        guard url.isFileURL, Darwin.lstat(url.path, &st) == 0 else {
            throw FileQuickConvertError.invalidSource
        }
        let mode = st.st_mode & S_IFMT
        guard mode == S_IFREG || mode == S_IFDIR else {
            throw FileQuickConvertError.invalidSource
        }
    }

    private static func validateRegularSource(_ url: URL, maxBytes: Int64) throws {
        var st = stat()
        guard url.isFileURL, Darwin.lstat(url.path, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
            throw FileQuickConvertError.invalidSource
        }
        guard Int64(st.st_size) <= maxBytes else {
            throw FileQuickConvertError.exceedsLimit("Source file exceeds size limit.")
        }
    }

    private static func uniqueOutputURL(stem: String, ext: String, in directory: URL) throws -> URL {
        let safeStem = stem.isEmpty ? "converted" : stem
        for attempt in 0..<16 {
            let name = attempt == 0
                ? "\(safeStem).\(ext)"
                : "\(safeStem)-\(UUID().uuidString.prefix(5)).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            guard DropTrayManager.isContained(candidate, in: directory) else {
                throw FileQuickConvertError.containmentViolation
            }
            if !FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        throw FileQuickConvertError.encodeFailed
    }

    private static func uniqueOutputDirectory(stem: String, in directory: URL) throws -> URL {
        let safeStem = stem.isEmpty ? "extracted" : stem
        for attempt in 0..<16 {
            let name = attempt == 0
                ? safeStem
                : "\(safeStem)-\(UUID().uuidString.prefix(5))"
            let candidate = directory.appendingPathComponent(name, isDirectory: true)
            guard DropTrayManager.isContained(candidate, in: directory) else {
                throw FileQuickConvertError.containmentViolation
            }
            if !FileManager.default.fileExists(atPath: candidate.path) {
                try FileManager.default.createDirectory(at: candidate, withIntermediateDirectories: false)
                return candidate
            }
        }
        throw FileQuickConvertError.encodeFailed
    }
}
