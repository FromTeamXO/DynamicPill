import Combine
import Darwin
import Foundation
import SwiftUI

/// Safe, declarative animation specification for the resting closed-notch indicator.
/// Rendered purely with native SwiftUI vector shapes — zero network, JS, eval, `.blur()`,
/// `CIFilter`, `.shadow(radius:)`, or `.mask`.
struct IdleAnimationSpec: Equatable, Codable, Sendable {
    enum Style: String, Codable, CaseIterable, Sendable {
        case dot
        case pulse
        case orbit
        case wave
        case lottieFallback
    }

    var name: String
    var style: Style
    var colorHex: String
    var periodSeconds: Double
    var dotCount: Int

    static let defaultSpec = IdleAnimationSpec(
        name: "Calm Dot",
        style: .dot,
        colorHex: "#E6EBF5",
        periodSeconds: 3.2,
        dotCount: 1
    )
}

/// Strictly bounded parser for native `IdleAnimationSpec` JSON and basic Lottie metadata.
/// Never executes code, loads external assets, or fetches URLs.
enum IdleNotchAnimationParser {
    static let maxFileBytes = 256 * 1024
    static let maxNameLength = 48
    static let periodRange: ClosedRange<Double> = 0.8...8.0
    static let dotCountRange: ClosedRange<Int> = 1...7

    static func parse(data: Data, fileName: String = "custom.json") -> IdleAnimationSpec? {
        guard !data.isEmpty, data.count <= maxFileBytes else {
            return nil
        }

        guard let root = try? JSONSerialization.jsonObject(with: data, options: []),
              let object = root as? [String: Any] else {
            return nil
        }

        if let native = try? JSONDecoder().decode(IdleAnimationSpec.self, from: data) {
            return sanitized(native, fallbackName: baseName(from: fileName))
        }

        // Detect valid Lottie JSON (`v`, `fr`, `op`, `layers`) and map safely to `.lottieFallback`.
        guard let version = object["v"] as? String, !version.isEmpty,
              let frameRate = finiteNumber(object["fr"]), frameRate > 0,
              let outPoint = finiteNumber(object["op"]),
              let layers = object["layers"] as? [Any] else {
            return nil
        }

        let inPoint = finiteNumber(object["ip"]) ?? 0
        let rawPeriod = (outPoint - inPoint) / frameRate
        let clampedPeriod: Double
        if rawPeriod.isFinite && rawPeriod > 0 {
            clampedPeriod = min(max(rawPeriod, periodRange.lowerBound), periodRange.upperBound)
        } else {
            clampedPeriod = IdleAnimationSpec.defaultSpec.periodSeconds
        }

        let rawName = (object["nm"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = baseName(from: fileName)
        let name: String
        if let rawName, !rawName.isEmpty {
            name = String(rawName.prefix(maxNameLength))
        } else {
            name = fallback.isEmpty ? "Lottie" : fallback
        }

        let dots = min(max(layers.count, 2), 5)
        return IdleAnimationSpec(
            name: name,
            style: .lottieFallback,
            colorHex: IdleAnimationSpec.defaultSpec.colorHex,
            periodSeconds: clampedPeriod,
            dotCount: dots
        )
    }

    static func color(fromHex hex: String) -> Color {
        guard let normalized = normalizedHex(hex),
              let value = UInt32(normalized.dropFirst(), radix: 16) else {
            return PremiumPalette.pearl
        }
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        return Color(red: red, green: green, blue: blue)
    }

    private static func sanitized(_ spec: IdleAnimationSpec, fallbackName: String) -> IdleAnimationSpec {
        let trimmedName = spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName: String
        if !trimmedName.isEmpty {
            safeName = String(trimmedName.prefix(maxNameLength))
        } else {
            safeName = fallbackName.isEmpty ? "Custom" : fallbackName
        }

        let safeHex = normalizedHex(spec.colorHex) ?? IdleAnimationSpec.defaultSpec.colorHex
        let safePeriod: Double
        if spec.periodSeconds.isFinite {
            safePeriod = min(max(spec.periodSeconds, periodRange.lowerBound), periodRange.upperBound)
        } else {
            safePeriod = IdleAnimationSpec.defaultSpec.periodSeconds
        }
        let safeDots = min(max(spec.dotCount, dotCountRange.lowerBound), dotCountRange.upperBound)

        return IdleAnimationSpec(
            name: safeName,
            style: spec.style,
            colorHex: safeHex,
            periodSeconds: safePeriod,
            dotCount: safeDots
        )
    }

    private static func normalizedHex(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            trimmed.removeFirst()
        }
        guard trimmed.count == 6,
              trimmed.utf8.allSatisfy({ byte in
                  (byte >= 0x30 && byte <= 0x39) ||
                  (byte >= 0x41 && byte <= 0x46) ||
                  (byte >= 0x61 && byte <= 0x66)
              }) else {
            return nil
        }
        return "#" + trimmed.uppercased()
    }

    private static func baseName(from fileName: String) -> String {
        let last = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        let trimmed = last.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(maxNameLength))
    }

    private static func finiteNumber(_ raw: Any?) -> Double? {
        guard let number = raw as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else {
            return nil
        }
        let value = number.doubleValue
        return value.isFinite ? value : nil
    }
}

/// Persists the user's selected resting-notch idle animation spec and imports validated JSON safely.
@MainActor
final class IdleNotchAnimationStore: ObservableObject {
    private static let defaultsKey = "idleNotchAnimation.spec"

    @Published private(set) var spec: IdleAnimationSpec
    @Published private(set) var lastError: String?

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let saved = defaults?.data(forKey: Self.defaultsKey),
           let parsed = IdleNotchAnimationParser.parse(data: saved) {
            self.spec = parsed
        } else {
            self.spec = .defaultSpec
        }
    }

    @discardableResult
    func importJSON(data: Data, fileName: String = "custom.json") -> Bool {
        guard data.count <= IdleNotchAnimationParser.maxFileBytes else {
            lastError = "Animation JSON exceeds 256 KB limit."
            return false
        }
        guard let parsed = IdleNotchAnimationParser.parse(data: data, fileName: fileName) else {
            lastError = "Invalid animation JSON or unsupported format."
            return false
        }
        spec = parsed
        lastError = nil
        if let encoded = try? JSONEncoder().encode(parsed) {
            defaults?.set(encoded, forKey: Self.defaultsKey)
        }
        return true
    }

    @discardableResult
    func importFile(url: URL) -> Bool {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            lastError = "Could not open file (symlinks are not allowed)."
            return false
        }
        defer { Darwin.close(fd) }

        var info = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG else {
            lastError = "Selected path is not a regular file."
            return false
        }

        let maxBytes = IdleNotchAnimationParser.maxFileBytes
        guard info.st_size > 0, info.st_size <= off_t(maxBytes) else {
            lastError = info.st_size <= 0
                ? "Animation file is empty."
                : "Animation JSON exceeds 256 KB limit."
            return false
        }

        var data = Data()
        data.reserveCapacity(Int(info.st_size))
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count < 0 {
                if errno == EINTR { continue }
                lastError = "Failed to read animation file."
                return false
            }
            if count == 0 { break }
            data.append(contentsOf: chunk.prefix(count))
            if data.count > maxBytes {
                lastError = "Animation JSON exceeds 256 KB limit."
                return false
            }
        }

        return importJSON(data: data, fileName: url.lastPathComponent)
    }

    func reset() {
        spec = .defaultSpec
        lastError = nil
        defaults?.removeObject(forKey: Self.defaultsKey)
    }
}

/// Lightweight resting-notch visual renderer. Unmounts its `TimelineView` completely when
/// `!isActive` or `accessibilityReduceMotion` is enabled (`0%` idle CPU).
struct IdleNotchAnimationView: View {
    let spec: IdleAnimationSpec
    var isActive: Bool = true
    var size: CGFloat = 14

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tint = IdleNotchAnimationParser.color(fromHex: spec.colorHex)
        Group {
            if isActive && !reduceMotion {
                let interval = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.0 / 15.0 : 1.0 / 30.0
                TimelineView(.animation(minimumInterval: interval)) { context in
                    let period = max(IdleNotchAnimationParser.periodRange.lowerBound, spec.periodSeconds)
                    let raw = context.date.timeIntervalSinceReferenceDate / period
                    let phase = raw - floor(raw)
                    renderFrame(phase: phase, tint: tint)
                }
            } else {
                renderFrame(phase: 0, tint: tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func renderFrame(phase: Double, tint: Color) -> some View {
        let angle = phase * 2.0 * .pi
        switch spec.style {
        case .dot:
            let wave = 0.5 + 0.5 * sin(angle)
            let diameter = size * (0.34 + 0.14 * wave)
            Circle()
                .fill(tint.opacity(0.62 + 0.34 * wave))
                .frame(width: diameter, height: diameter)

        case .pulse:
            let ringSize = size * (0.36 + 0.62 * phase)
            ZStack {
                Circle()
                    .strokeBorder(tint.opacity((1.0 - phase) * 0.65), lineWidth: 1.0)
                    .frame(width: ringSize, height: ringSize)
                Circle()
                    .fill(tint.opacity(0.90))
                    .frame(width: size * 0.28, height: size * 0.28)
            }

        case .orbit:
            let count = min(max(spec.dotCount, 2), 5)
            let orbitRadius = size * 0.33
            let beadSize = max(2.2, size * 0.18)
            ZStack {
                Circle()
                    .fill(tint.opacity(0.45))
                    .frame(width: max(2.0, size * 0.16), height: max(2.0, size * 0.16))
                ForEach(0..<count, id: \.self) { index in
                    let theta = angle + (Double(index) / Double(count)) * 2.0 * .pi
                    Circle()
                        .fill(tint.opacity(0.55 + 0.40 * (0.5 + 0.5 * sin(theta))))
                        .frame(width: beadSize, height: beadSize)
                        .offset(
                            x: cos(theta) * orbitRadius,
                            y: sin(theta) * orbitRadius
                        )
                }
            }

        case .wave:
            let count = min(max(spec.dotCount, 3), 6)
            let barWidth = max(1.6, (size * 0.72) / CGFloat(count * 2 - 1))
            HStack(spacing: barWidth) {
                ForEach(0..<count, id: \.self) { index in
                    let offset = Double(index) * 0.85
                    let amp = 0.5 + 0.5 * sin(angle + offset)
                    Capsule(style: .continuous)
                        .fill(tint.opacity(0.60 + 0.36 * amp))
                        .frame(width: barWidth, height: max(2.4, size * (0.26 + 0.56 * amp)))
                }
            }

        case .lottieFallback:
            let count = min(max(spec.dotCount, 2), 5)
            let radius = size * 0.34
            ZStack {
                Circle()
                    .strokeBorder(tint.opacity(0.24), lineWidth: 0.9)
                    .frame(width: size * 0.84, height: size * 0.84)
                ForEach(0..<count, id: \.self) { index in
                    let theta = -angle + (Double(index) / Double(count)) * 2.0 * .pi
                    Circle()
                        .fill(tint.opacity(0.52 + 0.44 * (0.5 + 0.5 * cos(theta))))
                        .frame(width: max(2.0, size * 0.16), height: max(2.0, size * 0.16))
                        .offset(
                            x: cos(theta) * radius,
                            y: sin(theta) * radius
                        )
                }
            }
        }
    }
}
