import AppKit
import Foundation

enum ClipboardTransform: String, CaseIterable, Identifiable, Sendable {
    case prettyJSON
    case minifyJSON
    case base64Encode
    case base64Decode
    case urlEncode
    case urlDecode
    case uppercase
    case lowercase
    case titleCase
    case trimWhitespace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .prettyJSON: "Pretty JSON"
        case .minifyJSON: "Minify JSON"
        case .base64Encode: "Base64 Encode"
        case .base64Decode: "Base64 Decode"
        case .urlEncode: "URL Encode"
        case .urlDecode: "URL Decode"
        case .uppercase: "UPPERCASE"
        case .lowercase: "lowercase"
        case .titleCase: "Title Case"
        case .trimWhitespace: "Trim Whitespace"
        }
    }

    var shortLabel: String {
        switch self {
        case .prettyJSON: "JSON+"
        case .minifyJSON: "JSON-"
        case .base64Encode: "B64+"
        case .base64Decode: "B64-"
        case .urlEncode: "URL+"
        case .urlDecode: "URL-"
        case .uppercase: "AA"
        case .lowercase: "aa"
        case .titleCase: "Aa"
        case .trimWhitespace: "Trim"
        }
    }

    var symbol: String {
        switch self {
        case .prettyJSON: "curlybraces"
        case .minifyJSON: "curlybraces.square"
        case .base64Encode: "lock.doc"
        case .base64Decode: "lock.open"
        case .urlEncode: "link.badge.plus"
        case .urlDecode: "link"
        case .uppercase: "textformat.size.larger"
        case .lowercase: "textformat.size.smaller"
        case .titleCase: "textformat"
        case .trimWhitespace: "scissors"
        }
    }
}

/// Pure, deterministic clipboard text transformations.
/// Returns `nil` when input is invalid for a transform (never throws or corrupts the clipboard).
enum ClipboardTransforms {
    nonisolated static func apply(_ transform: ClipboardTransform, to input: String) -> String? {
        switch transform {
        case .prettyJSON: prettyJSON(input)
        case .minifyJSON: minifyJSON(input)
        case .base64Encode: base64Encode(input)
        case .base64Decode: base64Decode(input)
        case .urlEncode: urlEncode(input)
        case .urlDecode: urlDecode(input)
        case .uppercase: uppercase(input)
        case .lowercase: lowercase(input)
        case .titleCase: titleCase(input)
        case .trimWhitespace: trimWhitespace(input)
        }
    }

    nonisolated static func prettyJSON(_ input: String) -> String? {
        guard let data = input.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(object),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }

    nonisolated static func minifyJSON(_ input: String) -> String? {
        guard let data = input.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              JSONSerialization.isValidJSONObject(object),
              let compact = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: compact, encoding: .utf8)
    }

    nonisolated static func base64Encode(_ input: String) -> String? {
        guard let data = input.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
    }

    nonisolated static func base64Decode(_ input: String) -> String? {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let data = Data(base64Encoded: cleaned),
              let decoded = String(data: data, encoding: .utf8) else {
            return nil
        }
        return decoded
    }

    nonisolated static func urlEncode(_ input: String) -> String? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        return input.addingPercentEncoding(withAllowedCharacters: allowed)
    }

    nonisolated static func urlDecode(_ input: String) -> String? {
        input.removingPercentEncoding
    }

    nonisolated static func uppercase(_ input: String) -> String {
        input.uppercased()
    }

    nonisolated static func lowercase(_ input: String) -> String {
        input.lowercased()
    }

    nonisolated static func titleCase(_ input: String) -> String {
        input.capitalized
    }

    nonisolated static func trimWhitespace(_ input: String) -> String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    @discardableResult
    static func applyAndCopy(
        _ transform: ClipboardTransform,
        to input: String,
        pasteboard: NSPasteboard = .general
    ) -> String? {
        guard let result = apply(transform, to: input) else { return nil }
        pasteboard.clearContents()
        guard pasteboard.setString(result, forType: .string) else { return nil }
        return result
    }
}
