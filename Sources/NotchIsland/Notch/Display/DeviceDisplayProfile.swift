import CoreGraphics
import Darwin
import Foundation

public enum HardwareModelDetector {
    /// Returns the Mac hardware model identifier (e.g. `"MacBookPro18,3"`), or `"Unknown Mac"`.
    public static func modelIdentifier() -> String {
        var size: size_t = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 1 else {
            return "Unknown Mac"
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else {
            return "Unknown Mac"
        }
        let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        let decoded = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? "Unknown Mac" : decoded
    }
}

public enum DeviceProfilePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case autoDetect
    case macBookAir13
    case macBookAir15
    case macBookPro14
    case macBookPro16
    case nonNotchedMacBook
    case externalMonitor
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoDetect: return "Auto-Detect"
        case .macBookAir13: return "MacBook Air 13\""
        case .macBookAir15: return "MacBook Air 15\""
        case .macBookPro14: return "MacBook Pro 14\""
        case .macBookPro16: return "MacBook Pro 16\""
        case .nonNotchedMacBook: return "Non-Notched MacBook"
        case .externalMonitor: return "External Monitor"
        case .custom: return "Custom"
        }
    }

    public var defaultNotchSize: CGSize? {
        switch self {
        case .macBookAir13: return CGSize(width: 185, height: 32)
        case .macBookAir15: return CGSize(width: 185, height: 32)
        case .macBookPro14: return CGSize(width: 185, height: 38)
        case .macBookPro16: return CGSize(width: 212, height: 38)
        case .autoDetect, .nonNotchedMacBook, .externalMonitor, .custom:
            return nil
        }
    }

    public var isNotched: Bool? {
        switch self {
        case .autoDetect, .custom: return nil
        case .macBookAir13, .macBookAir15, .macBookPro14, .macBookPro16: return true
        case .nonNotchedMacBook, .externalMonitor: return false
        }
    }
}

public struct CustomDisplayMetrics: Codable, Equatable, Sendable {
    public var notchWidth: Double?
    public var notchHeight: Double?
    public var wingPadding: Double?
    public var maxWidth: Double?
    public var cornerRadius: Double?
    public var floatingTopInset: Double?

    public init(
        notchWidth: Double? = nil,
        notchHeight: Double? = nil,
        wingPadding: Double? = nil,
        maxWidth: Double? = nil,
        cornerRadius: Double? = nil,
        floatingTopInset: Double? = nil
    ) {
        self.notchWidth = notchWidth
        self.notchHeight = notchHeight
        self.wingPadding = wingPadding
        self.maxWidth = maxWidth
        self.cornerRadius = cornerRadius
        self.floatingTopInset = floatingTopInset
    }
}

public struct ResolvedNotchMetrics: Equatable, Sendable {
    public let hasNotch: Bool
    public let notchWidth: CGFloat
    public let notchHeight: CGFloat
    public let wingPadding: CGFloat
    public let maxWidth: CGFloat
    public let cornerRadius: CGFloat
    public let floatingTopInset: CGFloat
    public let scaleFactor: CGFloat
    public let summary: String

    public init(
        hasNotch: Bool,
        notchWidth: CGFloat,
        notchHeight: CGFloat,
        wingPadding: CGFloat,
        maxWidth: CGFloat,
        cornerRadius: CGFloat,
        floatingTopInset: CGFloat,
        scaleFactor: CGFloat,
        summary: String
    ) {
        self.hasNotch = hasNotch
        self.notchWidth = notchWidth
        self.notchHeight = notchHeight
        self.wingPadding = wingPadding
        self.maxWidth = maxWidth
        self.cornerRadius = cornerRadius
        self.floatingTopInset = floatingTopInset
        self.scaleFactor = scaleFactor
        self.summary = summary
    }
}

public enum DeviceDisplayProfile {
    public static func resolveMetrics(
        for display: DisplayInfo,
        mode: DeviceProfilePreset,
        override: CustomDisplayMetrics?,
        defaultWingPadding: Double,
        defaultMaxWidth: Double,
        defaultCapsuleHeight: Double,
        defaultCornerRadius: Double,
        defaultFloatingTopInset: Double,
        modelID: String = HardwareModelDetector.modelIdentifier()
    ) -> ResolvedNotchMetrics {
        let baseHasNotch: Bool
        let baseWidth: Double
        let baseHeight: Double

        switch mode {
        case .autoDetect, .custom:
            baseHasNotch = display.hasNotch
            if display.hasNotch {
                baseWidth = Double(display.notchWidth ?? 185)
                baseHeight = Double(display.safeAreaTop > 0 ? display.safeAreaTop : CGFloat(defaultCapsuleHeight))
            } else {
                baseWidth = 168
                baseHeight = defaultCapsuleHeight
            }
        case .macBookAir13, .macBookAir15, .macBookPro14, .macBookPro16:
            baseHasNotch = true
            let size = mode.defaultNotchSize ?? CGSize(width: 185, height: 32)
            baseWidth = Double(size.width)
            baseHeight = Double(size.height)
        case .nonNotchedMacBook, .externalMonitor:
            baseHasNotch = false
            baseWidth = 168
            baseHeight = defaultCapsuleHeight
        }

        let hasNotch = baseHasNotch
        let rawWidth = override?.notchWidth ?? baseWidth
        let rawHeight = override?.notchHeight ?? baseHeight
        let rawWing = override?.wingPadding ?? defaultWingPadding
        let rawMaxWidth = override?.maxWidth ?? defaultMaxWidth
        let rawCornerRadius = override?.cornerRadius ?? defaultCornerRadius
        let rawFloatingInset = override?.floatingTopInset ?? defaultFloatingTopInset

        let clampedHeight = clamp(rawHeight, to: 28.0...64.0)
        let clampedWing = clamp(rawWing, to: 0.0...80.0)
        let clampedMaxWidth = clamp(rawMaxWidth, to: 180.0...420.0)
        let clampedWidth = clamp(rawWidth, to: 120.0...clampedMaxWidth)
        let maxRadius = min(22.0, 0.45 * clampedHeight)
        let clampedCornerRadius = clamp(rawCornerRadius, to: 0.0...maxRadius)
        let clampedFloatingInset = clamp(rawFloatingInset, to: 0.0...20.0)

        let notchWidth = CGFloat(clampedWidth)
        let notchHeight = CGFloat(clampedHeight)
        let wingPadding = CGFloat(clampedWing)
        let maxWidth = CGFloat(clampedMaxWidth)
        let cornerRadius = CGFloat(clampedCornerRadius)
        let floatingTopInset = CGFloat(clampedFloatingInset)
        let scale = DisplayResolver.scaleFactor(for: notchHeight)

        let displayDetail = "\(modelID) · \(Int(display.frame.width.rounded()))×\(Int(display.frame.height.rounded())) pt @ \(Int(display.backingScaleFactor.rounded()))x"
        let shapeDetail = hasNotch
            ? "Notch \(Int(notchWidth.rounded()))×\(Int(notchHeight.rounded())) pt"
            : "Floating capsule"
        let summary = "\(displayDetail) · \(shapeDetail)"

        return ResolvedNotchMetrics(
            hasNotch: hasNotch,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            wingPadding: wingPadding,
            maxWidth: maxWidth,
            cornerRadius: cornerRadius,
            floatingTopInset: floatingTopInset,
            scaleFactor: scale,
            summary: summary
        )
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
