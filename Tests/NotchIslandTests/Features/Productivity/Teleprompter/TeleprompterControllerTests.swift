import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 1 — TeleprompterController")
@MainActor
struct TeleprompterControllerTests {
    @Test("Seeds welcome script and supports CRUD with 0600 persistence")
    func scriptCRUDAndPersistence() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter")
        defer { try? FileManager.default.removeItem(at: dir) }
        let storeURL = dir.appendingPathComponent("scripts.json")

        let controller = TeleprompterController(storageURL: storeURL)
        #expect(controller.scripts.count == 1)
        #expect(controller.selectedScript?.title == "Welcome Script")

        let added = controller.addScript(title: "  Keynote Intro  ", body: "Hello everyone.")
        #expect(added.title == "Keynote Intro")
        #expect(controller.selectedScriptID == added.id)
        #expect(controller.scripts.count == 2)
        #expect(try posixPermissions(at: storeURL) == 0o600)

        controller.updateScript(id: added.id, title: "Updated Intro", body: "Welcome aboard.")
        #expect(controller.selectedScript?.title == "Updated Intro")
        #expect(controller.selectedScript?.body == "Welcome aboard.")

        let reloaded = TeleprompterController(storageURL: storeURL)
        #expect(reloaded.scripts.count == 2)
        #expect(reloaded.scripts.first?.title == "Updated Intro")
        #expect(reloaded.scripts.first?.body == "Welcome aboard.")

        reloaded.deleteScript(id: added.id)
        #expect(reloaded.scripts.count == 1)
        #expect(reloaded.selectedScript?.title == "Welcome Script")
    }

    @Test("Clamps parameters, non-finite inputs, and 100 KB UTF-8 body safely")
    func clampingAndBodyLimit() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter-clamp")
        defer { try? FileManager.default.removeItem(at: dir) }
        let controller = TeleprompterController(storageURL: dir.appendingPathComponent("scripts.json"))

        #expect(TeleprompterController.clampedSpeed(10) == 60)
        #expect(TeleprompterController.clampedSpeed(900) == 320)
        #expect(TeleprompterController.clampedSpeed(.nan) == 145)
        #expect(TeleprompterController.clampedFontSize(8) == 14)
        #expect(TeleprompterController.clampedFontSize(60) == 28)
        #expect(TeleprompterController.clampedWidth(100) == 280)
        #expect(TeleprompterController.clampedWidth(999) == 560)
        #expect(TeleprompterController.clampedHeight(20) == 96)
        #expect(TeleprompterController.clampedHeight(500) == 220)
        #expect(TeleprompterController.clampedOpacity(0.1) == 0.55)
        #expect(TeleprompterController.clampedOpacity(1.5) == 0.98)

        controller.speedWPM = 500
        controller.fontSize = 40
        controller.panelWidth = 10
        controller.panelHeight = 900
        controller.opacity = 2.0
        #expect(controller.speedWPM == 320)
        #expect(controller.fontSize == 28)
        #expect(controller.panelWidth == 280)
        #expect(controller.panelHeight == 220)
        #expect(controller.opacity == 0.98)

        let hugeEmoji = String(repeating: "🎙", count: 30_000) // 120 KB UTF-8
        let script = controller.addScript(title: "Long", body: hugeEmoji)
        #expect(script.body.utf8.count <= TeleprompterController.maxBodyBytes)
        #expect(script.body.utf8.count % 4 == 0)
    }

    @Test("advanceOffset scales linearly and guards invalid elapsed values")
    func advanceOffsetMath() {
        let base = TeleprompterController.advanceOffset(current: 10, elapsed: 2, speedWPM: 150, fontSize: 18)
        let doubledSpeed = TeleprompterController.advanceOffset(current: 10, elapsed: 2, speedWPM: 300, fontSize: 18)
        #expect(base > 10)
        #expect(abs((doubledSpeed - 10) - 2 * (base - 10)) < 0.001)

        #expect(TeleprompterController.advanceOffset(current: 24, elapsed: 0, speedWPM: 150, fontSize: 18) == 24)
        #expect(TeleprompterController.advanceOffset(current: 24, elapsed: -5, speedWPM: 150, fontSize: 18) == 24)
        #expect(TeleprompterController.advanceOffset(current: 24, elapsed: .nan, speedWPM: 150, fontSize: 18) == 24)
        #expect(TeleprompterController.advanceOffset(current: .nan, elapsed: .infinity, speedWPM: 150, fontSize: 18) == 0)
    }

    @Test("Visibility, scrolling, reset, and nudge state transitions behave cleanly")
    func visibilityAndScrollControls() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter-state")
        defer { try? FileManager.default.removeItem(at: dir) }
        let controller = TeleprompterController(storageURL: dir.appendingPathComponent("scripts.json"))

        #expect(controller.isVisible == false)
        controller.toggleScroll()
        #expect(controller.isScrolling == false)

        controller.toggleVisibility()
        #expect(controller.isVisible == true)
        controller.toggleScroll()
        #expect(controller.isScrolling == true)

        controller.nudge(lines: 2)
        #expect(controller.scrollOffset > 0)
        controller.nudge(lines: -100)
        #expect(controller.scrollOffset == 0)

        controller.nudge(lines: 3)
        controller.resetPosition()
        #expect(controller.scrollOffset == 0)

        controller.toggleVisibility()
        #expect(controller.isVisible == false)
        #expect(controller.isScrolling == false)
    }

    @Test("adjustFontSize, adjustSpeed, adjustScrollOffset, and bounded nudge clamp cleanly")
    func boundedAdjustments() throws {
        let dir = try makeTempDirectory(prefix: "teleprompter-adjust")
        defer { try? FileManager.default.removeItem(at: dir) }
        let controller = TeleprompterController(storageURL: dir.appendingPathComponent("scripts.json"))

        controller.fontSize = 18
        controller.adjustFontSize(by: 2)
        #expect(controller.fontSize == 20)
        controller.adjustFontSize(by: .nan)
        #expect(controller.fontSize == 20)
        controller.adjustFontSize(by: 50)
        #expect(controller.fontSize == TeleprompterController.fontSizeRange.upperBound)
        controller.adjustFontSize(by: -50)
        #expect(controller.fontSize == TeleprompterController.fontSizeRange.lowerBound)

        controller.speedWPM = 145
        controller.adjustSpeed(by: -15)
        #expect(controller.speedWPM == 130)
        controller.adjustSpeed(by: .infinity)
        #expect(controller.speedWPM == 130)
        controller.adjustSpeed(by: 500)
        #expect(controller.speedWPM == TeleprompterController.speedRange.upperBound)

        controller.adjustScrollOffset(by: 42, maxOffset: 100)
        #expect(controller.scrollOffset == 42)
        controller.adjustScrollOffset(by: 120, maxOffset: 100)
        #expect(controller.scrollOffset == 100)
        controller.adjustScrollOffset(by: -250, maxOffset: 100)
        #expect(controller.scrollOffset == 0)
        controller.adjustScrollOffset(by: .nan, maxOffset: 100)
        #expect(controller.scrollOffset == 0)

        controller.nudge(lines: 10, maxOffset: 80)
        #expect(controller.scrollOffset == 80)
        controller.nudge(lines: -10, maxOffset: 80)
        #expect(controller.scrollOffset == 0)
    }
}
