import Foundation
import Testing
@testable import NotchIsland

@Suite("ModuleRegistry")
@MainActor
struct ModuleRegistryTests {
    @Test("Command palette action registry filters and reuses shared handlers")
    func actionRegistryAndPalette() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("dp-ws-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let model = ActivityModel(defaults: nil, trayDirectory: tempDir)

        var openedTab: ActivityTab?
        let actions = WorkspaceActionRegistry.actions(
            for: model,
            host: .init(openTab: { openedTab = $0 })
        )

        #expect(!actions.isEmpty)
        let modeMatches = WorkspaceActionRegistry.filter(actions: actions, query: "menu bar")
        #expect(modeMatches.contains(where: { $0.id == "mode.toggle" }))

        // Executing mode toggle switches shared model workspace state
        let initialMode = model.workspace.presentationMode
        modeMatches.first(where: { $0.id == "mode.toggle" })?.handler()
        #expect(model.workspace.presentationMode != initialMode)

        // Shelf open/share/remove are disabled when empty with clear reason
        let remove = actions.first(where: { $0.id == "shelf.removeLatest" })
        #expect(remove?.isEnabled == false)
        #expect(remove?.disabledReason == "File shelf is empty")

        // No invented AirDrop cancel/retry actions
        #expect(!actions.contains(where: { $0.id.lowercased().contains("cancelairdrop") || $0.id.lowercased().contains("retryairdrop") }))

        // Open Clock tab uses shared callback
        actions.first(where: { $0.id == "nav.openClock" })?.handler()
        #expect(openedTab == .clock)
    }
}
