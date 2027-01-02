import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 4 — MenuBarSeparatorController")
@MainActor
struct MenuBarSeparatorControllerTests {
    @Test("Defaults off, computes separator lengths, and persists enabled/hidden state without status items")
    func defaultsLengthsAndPersistence() {
        let (suiteName, defaults) = makeTestDefaults("menubar-sep")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(MenuBarSeparatorController.separatorLength(isHidden: true) == 10_000)
        #expect(MenuBarSeparatorController.separatorLength(isHidden: false) == 20)

        let controller = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        #expect(controller.isEnabled == false)
        #expect(controller.iconsHidden == false)

        controller.setEnabled(true)
        controller.toggleHidden()
        #expect(controller.isEnabled == true)
        #expect(controller.iconsHidden == true)

        let reloaded = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        #expect(reloaded.isEnabled == true)
        #expect(reloaded.iconsHidden == true)

        reloaded.setHidden(false)
        #expect(reloaded.iconsHidden == false)
        reloaded.setEnabled(false)
        #expect(reloaded.isEnabled == false)
        reloaded.stop()
        #expect(reloaded.isEnabled == false)
    }
}

@Suite("Wave 6B — MenuBarSeparator Auto-Rehide")
@MainActor
struct MenuBarAutoRehideTests {
    @Test("Clamps seconds, persists, schedules pending task on reveal, and cancels on hide/disable/stop")
    func autoRehideLifecycle() {
        let (suiteName, defaults) = makeTestDefaults("w6-rehide")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(MenuBarSeparatorController.clampedAutoRehideSeconds(-5) == 0)
        #expect(MenuBarSeparatorController.clampedAutoRehideSeconds(15) == 15)
        #expect(MenuBarSeparatorController.clampedAutoRehideSeconds(999) == 300)

        let controller = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        controller.setEnabled(true)
        controller.setHidden(false)
        controller.setAutoRehideSeconds(10)
        #expect(controller.autoRehideSeconds == 10)
        #expect(controller.isAutoRehidePending == true)

        controller.setHidden(true)
        #expect(controller.isAutoRehidePending == false)

        controller.toggleHidden()
        #expect(controller.iconsHidden == false)
        #expect(controller.isAutoRehidePending == true)

        controller.stop()
        #expect(controller.isAutoRehidePending == false)

        let reloaded = MenuBarSeparatorController(defaults: defaults, installStatusItems: false)
        #expect(reloaded.autoRehideSeconds == 10)
        reloaded.setEnabled(false)
        #expect(reloaded.isAutoRehidePending == false)
    }
}
