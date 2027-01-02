import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 5 — HapticFeedbackManager")
@MainActor
struct HapticFeedbackManagerTests {
    @Test("HapticFeedbackManager persists toggles and resets to agreed defaults")
    func hapticsDefaultsAndReset() {
        let (suiteName, defaults) = makeTestDefaults("haptics")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = HapticFeedbackManager(defaults: defaults)
        #expect(manager.hapticsEnabled == true)
        #expect(manager.isAlertEnabled(.trackChange) == false)
        for category in AlertCategory.allCases where category != .trackChange {
            #expect(manager.isAlertEnabled(category) == true)
        }

        manager.setHapticsEnabled(false)
        manager.setAlertEnabled(true, for: .trackChange)
        manager.setAlertEnabled(false, for: .downloads)

        let reloaded = HapticFeedbackManager(defaults: defaults)
        #expect(reloaded.hapticsEnabled == false)
        #expect(reloaded.isAlertEnabled(.trackChange) == true)
        #expect(reloaded.isAlertEnabled(.downloads) == false)

        reloaded.resetDefaults()
        #expect(reloaded.hapticsEnabled == true)
        #expect(reloaded.isAlertEnabled(.trackChange) == false)
        #expect(reloaded.isAlertEnabled(.downloads) == true)
    }
}
