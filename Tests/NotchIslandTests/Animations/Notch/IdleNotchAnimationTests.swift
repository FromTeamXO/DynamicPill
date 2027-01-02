import Foundation
import SwiftUI
import Testing
@testable import NotchIsland

@Suite("Wave 3 — IdleNotchAnimation")
@MainActor
struct IdleNotchAnimationTests {
    @Test("Parses native JSON with clamping and Lottie JSON safely to lottieFallback")
    func parserValidation() {
        let nativeJSON = Data(#"{"name":"  Aurora Wave  ","style":"wave","colorHex":"38bdf8","periodSeconds":99,"dotCount":20}"#.utf8)
        let native = IdleNotchAnimationParser.parse(data: nativeJSON)
        #expect(native?.name == "Aurora Wave")
        #expect(native?.style == .wave)
        #expect(native?.colorHex == "#38BDF8")
        #expect(native?.periodSeconds == IdleNotchAnimationParser.periodRange.upperBound)
        #expect(native?.dotCount == IdleNotchAnimationParser.dotCountRange.upperBound)

        let lottieJSON = Data(#"{"v":"5.7.4","nm":"Spinner","fr":30,"ip":0,"op":60,"layers":[{},{},{}]}"#.utf8)
        let lottie = IdleNotchAnimationParser.parse(data: lottieJSON)
        #expect(lottie?.name == "Spinner")
        #expect(lottie?.style == .lottieFallback)
        #expect(lottie?.periodSeconds == 2.0)
        #expect(lottie?.dotCount == 3)

        let oversized = Data(repeating: 0x20, count: IdleNotchAnimationParser.maxFileBytes + 1)
        #expect(IdleNotchAnimationParser.parse(data: oversized) == nil)
        #expect(IdleNotchAnimationParser.parse(data: Data("[1,2,3]".utf8)) == nil)
        #expect(IdleNotchAnimationParser.parse(data: Data("{broken".utf8)) == nil)

        #expect(IdleNotchAnimationParser.color(fromHex: "invalid") == PremiumPalette.pearl)
        #expect(IdleNotchAnimationParser.color(fromHex: "#E6EBF5") == IdleNotchAnimationParser.color(fromHex: "e6ebf5"))
    }

    @Test("Store persists imported JSON, rejects symlinks, and resets cleanly")
    func storeImportSymlinkAndReset() throws {
        let dir = try makeTempDirectory(prefix: "idle-anim")
        defer { try? FileManager.default.removeItem(at: dir) }
        let (suiteName, defaults) = makeTestDefaults("idle-anim")
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = IdleNotchAnimationStore(defaults: defaults)
        #expect(store.spec == .defaultSpec)

        let json = Data(##"{"name":"Orbit","style":"orbit","colorHex":"#89B4FA","periodSeconds":2.4,"dotCount":4}"##.utf8)
        #expect(store.importJSON(data: json, fileName: "orbit.json") == true)
        #expect(store.spec.style == .orbit)
        #expect(store.lastError == nil)

        let reloaded = IdleNotchAnimationStore(defaults: defaults)
        #expect(reloaded.spec.name == "Orbit")
        #expect(reloaded.spec.style == .orbit)

        // Symlinks must be rejected via O_NOFOLLOW.
        let targetFile = dir.appendingPathComponent("real.json")
        try json.write(to: targetFile)
        let symlink = dir.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: targetFile)
        #expect(reloaded.importFile(url: symlink) == false)
        #expect(reloaded.lastError != nil)

        reloaded.reset()
        #expect(reloaded.spec == .defaultSpec)
    }
}
