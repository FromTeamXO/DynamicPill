import AppKit
import Foundation

struct TextSnippet: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var trigger: String
    var body: String

    init(id: UUID = UUID(), title: String, trigger: String, body: String) {
        self.id = id
        self.title = title
        self.trigger = trigger
        self.body = body
    }
}

struct PinnedApp: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var bundleID: String
    var path: String

    init(id: UUID = UUID(), name: String, bundleID: String, path: String) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.path = path
    }
}

@MainActor
final class SnippetsAndLauncherStore: ObservableObject {
    private enum Keys {
        static let snippets = "productivity.snippets"
        static let pinnedApps = "productivity.pinnedApps"
    }

    @Published private(set) var snippets: [TextSnippet]
    @Published private(set) var pinnedApps: [PinnedApp]

    private let defaults: UserDefaults?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    static func defaultSnippets() -> [TextSnippet] {
        [
            TextSnippet(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000101") ?? UUID(),
                title: "Today's Date",
                trigger: "/date",
                body: ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
            ),
            TextSnippet(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000102") ?? UUID(),
                title: "Email Reply",
                trigger: "/thanks",
                body: "Thanks for reaching out! I'll take a look and get back to you shortly."
            ),
        ]
    }

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: Keys.snippets),
           let decoded = try? decoder.decode([TextSnippet].self, from: data) {
            self.snippets = decoded
        } else {
            self.snippets = Self.defaultSnippets()
        }

        if let data = defaults?.data(forKey: Keys.pinnedApps),
           let decoded = try? decoder.decode([PinnedApp].self, from: data) {
            self.pinnedApps = decoded
        } else {
            self.pinnedApps = []
        }
    }

    @discardableResult
    func addSnippet(title: String, trigger: String, body: String) -> TextSnippet? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !body.isEmpty else { return nil }
        let snippet = TextSnippet(title: cleanTitle, trigger: cleanTrigger, body: body)
        snippets.append(snippet)
        persistSnippets()
        return snippet
    }

    func removeSnippet(id: UUID) {
        let before = snippets.count
        snippets.removeAll { $0.id == id }
        if snippets.count != before {
            persistSnippets()
        }
    }

    @discardableResult
    func pasteSnippet(_ snippet: TextSnippet, pasteboard: NSPasteboard = .general) -> String {
        pasteboard.clearContents()
        pasteboard.setString(snippet.body, forType: .string)
        return snippet.title
    }

    @discardableResult
    func addApp(url: URL) -> PinnedApp? {
        guard url.isFileURL else { return nil }
        let standardized = url.standardizedFileURL
        let bundle = Bundle(url: standardized)
        let bundleID = bundle?.bundleIdentifier ?? ""
        let rawName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? standardized.deletingPathExtension().lastPathComponent
        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return nil }

        // Deduplicate by bundleID (when present) or path.
        if let existing = pinnedApps.first(where: {
            (!bundleID.isEmpty && $0.bundleID == bundleID) || $0.path == standardized.path
        }) {
            return existing
        }

        let app = PinnedApp(name: cleanName, bundleID: bundleID, path: standardized.path)
        pinnedApps.append(app)
        persistApps()
        return app
    }

    func removeApp(id: UUID) {
        let before = pinnedApps.count
        pinnedApps.removeAll { $0.id == id }
        if pinnedApps.count != before {
            persistApps()
        }
    }

    func openApp(_ app: PinnedApp) {
        let url = URL(fileURLWithPath: app.path)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    private func persistSnippets() {
        guard let data = try? encoder.encode(snippets) else { return }
        defaults?.set(data, forKey: Keys.snippets)
    }

    private func persistApps() {
        guard let data = try? encoder.encode(pinnedApps) else { return }
        defaults?.set(data, forKey: Keys.pinnedApps)
    }
}
