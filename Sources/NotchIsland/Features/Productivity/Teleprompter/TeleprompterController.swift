import Foundation
import CoreGraphics

/// Persisted teleprompter script entry.
struct TeleprompterScript: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var title: String
    var body: String
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        body: String,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.updatedAt = updatedAt
    }
}

/// Manages below-camera teleprompter scripts, preferences, and deterministic scroll state.
/// Zero background timers or polling tasks: frame progression runs solely inside the overlay's
/// `TimelineView` while `isVisible && isScrolling`.
@MainActor
final class TeleprompterController: ObservableObject {
    static let maxScripts = 200
    static let maxBodyBytes = 100 * 1024
    static let speedRange: ClosedRange<Double> = 60...320
    static let fontSizeRange: ClosedRange<Double> = 14...28
    static let widthRange: ClosedRange<Double> = 280...560
    static let heightRange: ClosedRange<Double> = 96...220
    static let opacityRange: ClosedRange<Double> = 0.55...0.98

    private static let defaultSpeedWPM: Double = 145
    private static let defaultFontSize: Double = 18
    private static let defaultPanelWidth: Double = 420
    private static let defaultPanelHeight: Double = 148
    private static let defaultOpacity: Double = 0.88
    private static let estimatedWordsPerLine: Double = 7.5
    private static let lineHeightMultiplier: Double = 1.48

    @Published private(set) var scripts: [TeleprompterScript] = []
    @Published var selectedScriptID: UUID?
    @Published private(set) var isVisible: Bool = false
    @Published private(set) var isScrolling: Bool = false
    @Published private(set) var scrollOffset: CGFloat = 0

    @Published var speedWPM: Double = TeleprompterController.defaultSpeedWPM {
        didSet {
            let clamped = Self.clampedSpeed(speedWPM)
            if speedWPM != clamped { speedWPM = clamped }
        }
    }

    @Published var fontSize: Double = TeleprompterController.defaultFontSize {
        didSet {
            let clamped = Self.clampedFontSize(fontSize)
            if fontSize != clamped { fontSize = clamped }
        }
    }

    @Published var panelWidth: Double = TeleprompterController.defaultPanelWidth {
        didSet {
            let clamped = Self.clampedWidth(panelWidth)
            if panelWidth != clamped { panelWidth = clamped }
        }
    }

    @Published var panelHeight: Double = TeleprompterController.defaultPanelHeight {
        didSet {
            let clamped = Self.clampedHeight(panelHeight)
            if panelHeight != clamped { panelHeight = clamped }
        }
    }

    @Published var opacity: Double = TeleprompterController.defaultOpacity {
        didSet {
            let clamped = Self.clampedOpacity(opacity)
            if opacity != clamped { opacity = clamped }
        }
    }

    @Published var stealthFromScreenShare: Bool = true

    private let storageURL: URL

    init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.storageURL = appSupport
                .appendingPathComponent("NotchIsland", isDirectory: true)
                .appendingPathComponent("Teleprompter", isDirectory: true)
                .appendingPathComponent("scripts.json")
        }
        load()
    }

    var selectedScript: TeleprompterScript? {
        if let selectedScriptID,
           let match = scripts.first(where: { $0.id == selectedScriptID }) {
            return match
        }
        return scripts.first
    }

    static func clampedSpeed(_ value: Double) -> Double {
        guard value.isFinite else { return defaultSpeedWPM }
        return min(speedRange.upperBound, max(speedRange.lowerBound, value))
    }

    static func clampedFontSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultFontSize }
        return min(fontSizeRange.upperBound, max(fontSizeRange.lowerBound, value))
    }

    static func clampedWidth(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPanelWidth }
        return min(widthRange.upperBound, max(widthRange.lowerBound, value))
    }

    static func clampedHeight(_ value: Double) -> Double {
        guard value.isFinite else { return defaultPanelHeight }
        return min(heightRange.upperBound, max(heightRange.lowerBound, value))
    }

    static func clampedOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultOpacity }
        return min(opacityRange.upperBound, max(opacityRange.lowerBound, value))
    }

    /// Deterministically advances vertical scroll offset in points from speaking speed and font size.
    static func advanceOffset(
        current: CGFloat,
        elapsed: TimeInterval,
        speedWPM: Double,
        fontSize: Double
    ) -> CGFloat {
        let base = current.isFinite ? max(0, current) : 0
        guard elapsed.isFinite, elapsed > 0 else { return base }
        let safeSpeed = clampedSpeed(speedWPM)
        let safeFont = clampedFontSize(fontSize)
        let linesPerSecond = (safeSpeed / 60.0) / estimatedWordsPerLine
        let pointsPerLine = safeFont * lineHeightMultiplier
        let delta = CGFloat(elapsed * linesPerSecond * pointsPerLine)
        return max(0, base + delta)
    }

    static func clampedBody(_ body: String) -> String {
        let utf8 = body.utf8
        guard utf8.count > maxBodyBytes else { return body }
        var end = utf8.index(utf8.startIndex, offsetBy: maxBodyBytes)
        while end > utf8.startIndex && (utf8[end] & 0b1100_0000) == 0b1000_0000 {
            end = utf8.index(before: end)
        }
        return String(body[..<end])
    }

    private static func normalizedTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled Script" : trimmed
    }

    @discardableResult
    func addScript(title: String, body: String) -> TeleprompterScript {
        let script = TeleprompterScript(
            title: Self.normalizedTitle(title),
            body: Self.clampedBody(body),
            updatedAt: Date()
        )
        scripts.insert(script, at: 0)
        if scripts.count > Self.maxScripts {
            scripts = Array(scripts.prefix(Self.maxScripts))
        }
        selectedScriptID = script.id
        scrollOffset = 0
        save()
        return script
    }

    func updateScript(id: UUID, title: String, body: String) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[index].title = Self.normalizedTitle(title)
        scripts[index].body = Self.clampedBody(body)
        scripts[index].updatedAt = Date()
        save()
    }

    func deleteScript(id: UUID) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts.remove(at: index)
        if selectedScriptID == id {
            selectedScriptID = scripts.first?.id
            scrollOffset = 0
        }
        if scripts.isEmpty {
            isScrolling = false
        }
        save()
    }

    func toggleVisibility() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show(scriptID: UUID? = nil) {
        if let scriptID, scripts.contains(where: { $0.id == scriptID }) {
            if selectedScriptID != scriptID {
                scrollOffset = 0
            }
            selectedScriptID = scriptID
        } else if selectedScriptID == nil || !scripts.contains(where: { $0.id == selectedScriptID }) {
            selectedScriptID = scripts.first?.id
        }
        isVisible = true
    }

    func hide() {
        isScrolling = false
        isVisible = false
    }

    func toggleScroll() {
        if isScrolling {
            isScrolling = false
            return
        }
        guard isVisible, selectedScript != nil else { return }
        isScrolling = true
    }

    func resetPosition() {
        scrollOffset = 0
    }

    func nudge(lines: Double, maxOffset: CGFloat? = nil) {
        guard lines.isFinite else { return }
        let lineHeight = CGFloat(Self.clampedFontSize(fontSize) * Self.lineHeightMultiplier)
        adjustScrollOffset(by: CGFloat(lines) * lineHeight, maxOffset: maxOffset)
    }

    func adjustScrollOffset(by delta: CGFloat, maxOffset: CGFloat? = nil) {
        guard delta.isFinite else { return }
        let candidate = max(0, scrollOffset + delta)
        if let maxOffset, maxOffset.isFinite, maxOffset > 0 {
            scrollOffset = min(maxOffset, candidate)
        } else {
            scrollOffset = candidate
        }
    }

    func setScrollOffset(_ value: CGFloat) {
        guard value.isFinite else { return }
        scrollOffset = max(0, value)
    }

    func pauseAtEnd(maxOffset: CGFloat) {
        if maxOffset.isFinite {
            scrollOffset = max(0, maxOffset)
        }
        isScrolling = false
    }

    func adjustSpeed(by delta: Double) {
        guard delta.isFinite else { return }
        speedWPM = Self.clampedSpeed(speedWPM + delta)
    }

    func adjustFontSize(by delta: Double) {
        guard delta.isFinite else { return }
        fontSize = Self.clampedFontSize(fontSize + delta)
    }

    private func load() {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? makeDecoder().decode([TeleprompterScript].self, from: data) {
            let bounded = Array(decoded.prefix(Self.maxScripts)).map { script in
                TeleprompterScript(
                    id: script.id,
                    title: Self.normalizedTitle(script.title),
                    body: Self.clampedBody(script.body),
                    updatedAt: script.updatedAt
                )
            }
            scripts = bounded
        }
        if scripts.isEmpty {
            let welcome = TeleprompterScript(
                title: "Welcome Script",
                body: """
                Keep your eyes right near the camera lens as the lines glide past the guide marker.

                Hover to adjust reading speed, reset position, or toggle screen-share stealth.

                Press Space to pause or resume, Up and Down arrows to nudge, and Escape to close.
                """,
                updatedAt: Date()
            )
            scripts = [welcome]
        }
        selectedScriptID = scripts.first?.id
    }

    private func save() {
        let dir = storageURL.deletingLastPathComponent()
        let fm = FileManager.default
        do {
            try fm.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try makeEncoder().encode(scripts)
            let tempURL = dir.appendingPathComponent(".\(storageURL.lastPathComponent).\(UUID().uuidString).tmp")
            guard fm.createFile(
                atPath: tempURL.path,
                contents: data,
                attributes: [.posixPermissions: 0o600]
            ) else {
                return
            }
            if Darwin.rename(tempURL.path, storageURL.path) != 0 {
                try? fm.removeItem(at: tempURL)
            }
        } catch {
            // Silently skip persistence failure so live prompting stays uninterrupted.
        }
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
