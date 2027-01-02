import AppKit
import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 6B — ClipboardTransforms")
@MainActor
struct ClipboardTransformsTests {
    @Test("Applies all 10 deterministic transforms accurately")
    func allTransforms() throws {
        let pretty = try #require(ClipboardTransforms.apply(.prettyJSON, to: #"{"b":2,"a":1}"#))
        #expect(pretty.contains("\n"))
        #expect(pretty.range(of: "\"a\"")!.lowerBound < pretty.range(of: "\"b\"")!.lowerBound)

        let minified = try #require(ClipboardTransforms.apply(.minifyJSON, to: "{\n  \"b\": 2,\n  \"a\": 1\n}"))
        #expect(minified == #"{"a":1,"b":2}"#)

        let encoded = try #require(ClipboardTransforms.apply(.base64Encode, to: "Dynamic Pill"))
        #expect(encoded == "RHluYW1pYyBQaWxs")
        #expect(ClipboardTransforms.apply(.base64Decode, to: "  \(encoded)\n") == "Dynamic Pill")

        let urlEncoded = try #require(ClipboardTransforms.apply(.urlEncode, to: "a b&c=1"))
        #expect(urlEncoded.contains("%20") && urlEncoded.contains("%26") && urlEncoded.contains("%3D"))
        #expect(ClipboardTransforms.apply(.urlDecode, to: urlEncoded) == "a b&c=1")

        #expect(ClipboardTransforms.apply(.uppercase, to: "hello") == "HELLO")
        #expect(ClipboardTransforms.apply(.lowercase, to: "HELLO") == "hello")
        #expect(ClipboardTransforms.apply(.titleCase, to: "hello dynamic pill") == "Hello Dynamic Pill")
        #expect(ClipboardTransforms.apply(.trimWhitespace, to: "  hi   there \n") == "hi   there")
    }

    @Test("Invalid JSON or Base64 returns nil and leaves existing pasteboard untouched")
    func invalidInputPreservesPasteboard() {
        #expect(ClipboardTransforms.apply(.prettyJSON, to: "{bad json") == nil)
        #expect(ClipboardTransforms.apply(.minifyJSON, to: "not-json") == nil)
        #expect(ClipboardTransforms.apply(.base64Decode, to: "%%%not-base64%%%") == nil)

        let pb = NSPasteboard(name: NSPasteboard.Name("dp.test.transform.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        pb.setString("KEEP_ME", forType: .string)

        #expect(ClipboardTransforms.applyAndCopy(.prettyJSON, to: "{invalid", pasteboard: pb) == nil)
        #expect(pb.string(forType: .string) == "KEEP_ME")

        let result = ClipboardTransforms.applyAndCopy(.uppercase, to: "ok", pasteboard: pb)
        #expect(result == "OK")
        #expect(pb.string(forType: .string) == "OK")
    }
}
