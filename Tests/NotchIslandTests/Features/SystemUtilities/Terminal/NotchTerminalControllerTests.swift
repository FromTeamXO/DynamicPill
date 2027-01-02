import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 3 — NotchTerminalController")
@MainActor
struct NotchTerminalControllerTests {
    @Test("stripANSI removes CSI and OSC escapes and normalizes line endings")
    func stripANSIEscapes() {
        let raw = "\u{1B}]0;Terminal Title\u{07}\u{1B}[32mOK\u{1B}[0m\r\nLine2\rLine3"
        #expect(NotchTerminalController.stripANSI(raw) == "OK\nLine2\nLine3")
    }

    @Test("appendBounded enforces UTF-8-safe byte cap and line cap")
    func appendBoundedLimits() {
        let lines = NotchTerminalController.appendBounded("a\nb\nc\nd", chunk: "\ne", maxBytes: 1024, maxLines: 3)
        #expect(lines == "c\nd\ne")

        let emojis = String(repeating: "🚀", count: 40) // 160 UTF-8 bytes
        let bounded = NotchTerminalController.appendBounded("", chunk: emojis, maxBytes: 10, maxLines: 10)
        #expect(bounded.utf8.count <= 10)
        #expect(bounded.utf8.count % 4 == 0)
        #expect(!bounded.contains("\u{FFFD}"))
    }

    @Test("resolvedShellPath validates allowlisted executables and init does not spawn")
    func shellResolutionAndIdleInit() {
        #expect(NotchTerminalController.resolvedShellPath("/bin/zsh") == "/bin/zsh")
        #expect(NotchTerminalController.resolvedShellPath("/tmp/not-a-valid-shell") == "/bin/zsh")
        #expect(NotchTerminalController.resolvedShellPath(nil) == "/bin/zsh")

        let terminal = NotchTerminalController(shell: "/tmp/invalid-shell")
        #expect(terminal.isRunning == false)
        #expect(terminal.currentShell == "/bin/zsh")
        #expect(terminal.outputText.isEmpty)
    }
}
