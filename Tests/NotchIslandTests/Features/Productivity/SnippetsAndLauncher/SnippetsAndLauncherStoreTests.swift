import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("SnippetsAndLauncherStore")
@MainActor
struct SnippetsAndLauncherStoreTests {
    @Test("SnippetsAndLauncherStore starter snippets, add/remove, paste, and persistence")
    func snippetsStoreLifecycle() {
        let (suiteName, defaults) = makeTestDefaults("m3.snippets")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SnippetsAndLauncherStore(defaults: defaults)
        #expect(store.snippets.count == 2)
        #expect(store.pinnedApps.isEmpty)

        let added = store.addSnippet(title: "Signature", trigger: "/sig", body: "Best,\nDynamic Pill")
        #expect(added != nil)
        #expect(store.snippets.count == 3)

        let pb = NSPasteboard(name: NSPasteboard.Name("test.m3.snip.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        if let added {
            let pastedTitle = store.pasteSnippet(added, pasteboard: pb)
            #expect(pastedTitle == "Signature")
            #expect(pb.string(forType: .string) == "Best,\nDynamic Pill")
        }

        // Reload persists added snippet
        let reloaded = SnippetsAndLauncherStore(defaults: defaults)
        #expect(reloaded.snippets.count == 3)
        #expect(reloaded.snippets.contains { $0.title == "Signature" })

        if let id = added?.id {
            reloaded.removeSnippet(id: id)
            #expect(reloaded.snippets.count == 2)
        }
    }
}
