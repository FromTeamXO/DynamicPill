import AppKit
import Foundation
import Testing
@testable import NotchIsland

private actor CaptureCallLog {
    private(set) var calls: [[String]] = []
    private var behavior: @Sendable ([String]) throws -> ProcessRunner.Output

    init(behavior: @escaping @Sendable ([String]) throws -> ProcessRunner.Output) {
        self.behavior = behavior
    }

    func setBehavior(_ next: @escaping @Sendable ([String]) throws -> ProcessRunner.Output) {
        behavior = next
    }

    func invoke(_ args: [String]) throws -> ProcessRunner.Output {
        calls.append(args)
        return try behavior(args)
    }

    func recordedCalls() -> [[String]] {
        calls
    }
}

@Suite("Wave 4 — ScreenCaptureController")
@MainActor
struct ScreenCaptureControllerTests {
    @Test("Builds safe argument arrays and contained PNG capture URLs")
    func argumentsAndURLs() throws {
        let dir = try makeTempDirectory(prefix: "capture-url")
        defer { try? FileManager.default.removeItem(at: dir) }

        #expect(ScreenCaptureController.arguments(for: .selection, outputPath: "/tmp/out.png") == ["-i", "-x", "/tmp/out.png"])
        #expect(ScreenCaptureController.arguments(for: .window, outputPath: "/tmp/out.png") == ["-W", "-x", "/tmp/out.png"])
        #expect(ScreenCaptureController.arguments(for: .fullScreen, outputPath: "/tmp/out.png") == ["-x", "/tmp/out.png"])

        let date = Date(timeIntervalSince1970: 1_760_000_000)
        let url = ScreenCaptureController.sanitizedCaptureURL(in: dir, timestamp: date)
        let canonicalPrefix = dir.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        #expect(url.path.hasPrefix(canonicalPrefix))
        #expect(url.pathExtension == "png")
        #expect(url.lastPathComponent.hasPrefix("Capture-"))
    }

    @Test("Handles success, user cancel, and failure cleanly with injected executor")
    func captureLifecycle() async throws {
        let dir = try makeTempDirectory(prefix: "capture-exec")
        defer { try? FileManager.default.removeItem(at: dir) }

        // Minimal valid 1x1 PNG bytes.
        let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let log = CaptureCallLog { args in
            if let path = args.last {
                try tinyPNG.write(to: URL(fileURLWithPath: path))
            }
            return ProcessRunner.Output(exitCode: 0, terminationReason: .exit, stdout: Data(), stderr: Data())
        }

        let controller = ScreenCaptureController(
            executor: { args, _ in try await log.invoke(args) },
            outputDirectory: dir
        )

        var statuses: [(String, Bool)] = []
        controller.onStatus = { message, isError in
            statuses.append((message, isError))
        }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("dp.test.capture.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        let captured = try #require(await controller.capture(mode: .selection, tray: nil, pasteboard: pasteboard))
        #expect(controller.lastCapturedURL == captured)
        #expect(controller.lastError == nil)
        #expect(statuses.last?.1 == false)
        #expect(FileManager.default.fileExists(atPath: captured.path))

        // Cancel: exit 1 with empty stderr returns nil without recording lastError.
        await log.setBehavior { _ in
            ProcessRunner.Output(exitCode: 1, terminationReason: .exit, stdout: Data(), stderr: Data())
        }
        let cancelled = await controller.capture(mode: .window, tray: nil, pasteboard: nil)
        #expect(cancelled == nil)
        #expect(controller.lastError == nil)

        // Failure: exit 1 with stderr sets lastError and reports error status.
        await log.setBehavior { _ in
            ProcessRunner.Output(
                exitCode: 1,
                terminationReason: .exit,
                stdout: Data(),
                stderr: Data("Permission denied".utf8)
            )
        }
        let failed = await controller.capture(mode: .fullScreen, tray: nil, pasteboard: nil)
        #expect(failed == nil)
        #expect(controller.lastError == "Permission denied")
        #expect(statuses.last?.1 == true)

        let calls = await log.recordedCalls()
        #expect(calls.count == 3)
        #expect(calls[0].prefix(2) == ["-i", "-x"])
        #expect(calls[1].prefix(2) == ["-W", "-x"])
        #expect(calls[2].prefix(1) == ["-x"])
    }
}
