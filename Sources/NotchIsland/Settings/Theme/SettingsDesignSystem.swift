import SwiftUI

enum SettingsAppearance: String, CaseIterable, Identifiable, Sendable {
    case obsidianTitanium
    case cyberAurora

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidianTitanium: "Obsidian Titanium"
        case .cyberAurora: "Cyber Aurora"
        }
    }
}

private struct SettingsAppearanceEnvironmentKey: EnvironmentKey {
    static let defaultValue: SettingsAppearance = .obsidianTitanium
}

extension EnvironmentValues {
    var settingsAppearance: SettingsAppearance {
        get { self[SettingsAppearanceEnvironmentKey.self] }
        set { self[SettingsAppearanceEnvironmentKey.self] = newValue }
    }
}

@MainActor
final class SettingsThemeStore: ObservableObject {
    nonisolated static let defaultsKey = "settings.appearance"

    @Published private(set) var appearance: SettingsAppearance

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let raw = defaults?.string(forKey: Self.defaultsKey),
           let parsed = SettingsAppearance(rawValue: raw) {
            self.appearance = parsed
        } else {
            self.appearance = .obsidianTitanium
        }
    }

    func setAppearance(_ newAppearance: SettingsAppearance) {
        appearance = newAppearance
        defaults?.set(newAppearance.rawValue, forKey: Self.defaultsKey)
    }
}

enum CyberPalette {
    static let obsidian = Color(red: 0.027, green: 0.031, blue: 0.059)       // #07080F
    static let cardFill = Color.white.opacity(0.055)
    static let auroraCyan = Color(red: 0.0, green: 0.941, blue: 1.0)         // #00F0FF
    static let auroraViolet = Color(red: 0.545, green: 0.361, blue: 0.965)   // #8B5CF6
    static let auroraPink = Color(red: 1.0, green: 0.180, blue: 0.576)       // #FF2E93
    static let neonMint = Color(red: 0.063, green: 0.961, blue: 0.627)       // #10F5A0
    static let neonAmber = Color(red: 1.0, green: 0.690, blue: 0.125)        // #FFB020
    static let neonSky = Color(red: 0.220, green: 0.741, blue: 0.973)        // #38BDF8
    static let neonCoral = Color(red: 1.0, green: 0.302, blue: 0.427)        // #FF4D6D
}

/// Deep obsidian canvas supporting calm Obsidian Titanium (default) and drifting Cyber Aurora
/// (zero `.blur()`, zero `CIFilter`, zero `.shadow(radius:)`, zero `.mask`).
struct CyberAuroraBackdrop: View {
    var appearanceOverride: SettingsAppearance? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.settingsAppearance) private var envAppearance

    var body: some View {
        let active = appearanceOverride ?? envAppearance
        if active == .obsidianTitanium {
            ZStack {
                LinearGradient(
                    colors: [PremiumPalette.obsidianTop, PremiumPalette.obsidianBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    colors: [PremiumPalette.pearl.opacity(0.055), Color.clear],
                    center: UnitPoint(x: 0.22, y: 0.08),
                    startRadius: 20,
                    endRadius: 520
                )
            }
            .ignoresSafeArea()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: reduceMotion)) { context in
                let t = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate
                let c1 = UnitPoint(x: 0.14 + 0.06 * sin(t * 0.24), y: 0.12 + 0.05 * cos(t * 0.19))
                let c2 = UnitPoint(x: 0.88 + 0.05 * cos(t * 0.21), y: 0.40 + 0.07 * sin(t * 0.17))
                let c3 = UnitPoint(x: 0.52 + 0.07 * sin(t * 0.18 + 1.4), y: 0.94 + 0.04 * cos(t * 0.23))

                ZStack {
                    CyberPalette.obsidian
                    RadialGradient(
                        colors: [CyberPalette.auroraCyan.opacity(0.14), Color.clear],
                        center: c1,
                        startRadius: 20,
                        endRadius: 420
                    )
                    RadialGradient(
                        colors: [CyberPalette.auroraViolet.opacity(0.15), Color.clear],
                        center: c2,
                        startRadius: 30,
                        endRadius: 460
                    )
                    RadialGradient(
                        colors: [CyberPalette.auroraPink.opacity(0.11), Color.clear],
                        center: c3,
                        startRadius: 20,
                        endRadius: 440
                    )
                }
                .ignoresSafeArea()
            }
        }
    }
}

struct CyberStatusChip: View {
    let text: String
    let color: Color
    var icon: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(color.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.38), lineWidth: 0.7))
    }
}

struct CyberGlassCard<Content: View>: View {
    let title: String?
    let subtitle: String?
    let icon: String?
    let accent: Color
    let badge: String?
    let interactiveTilt: Bool
    let appearanceOverride: SettingsAppearance?
    @ViewBuilder let content: () -> Content

    @State private var isHovered = false
    @State private var tiltX: Double = 0
    @State private var tiltY: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.settingsAppearance) private var envAppearance

    init(
        title: String? = nil,
        subtitle: String? = nil,
        icon: String? = nil,
        accent: Color = CyberPalette.auroraCyan,
        badge: String? = nil,
        interactiveTilt: Bool = false,
        appearance: SettingsAppearance? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.accent = accent
        self.badge = badge
        self.interactiveTilt = interactiveTilt
        self.appearanceOverride = appearance
        self.content = content
    }

    private var isObsidian: Bool {
        (appearanceOverride ?? envAppearance) == .obsidianTitanium
    }

    private var effectiveAccent: Color {
        isObsidian ? PremiumPalette.calmAccent(from: accent) : accent
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let rimTop = isObsidian
            ? (isHovered ? Color.white.opacity(0.22) : PremiumPalette.rimTop)
            : accent.opacity(isHovered ? 0.55 : 0.22)
        let rimMid = isObsidian
            ? (isHovered ? Color.white.opacity(0.08) : PremiumPalette.rimMid)
            : Color.white.opacity(isHovered ? 0.14 : 0.08)
        let rimBottom = isObsidian
            ? (isHovered ? Color.white.opacity(0.13) : PremiumPalette.rimBottom)
            : Color.white.opacity(0.06)
        let rimGrad = LinearGradient(colors: [rimTop, rimMid, rimBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
        let activeTilt = interactiveTilt && !reduceMotion

        VStack(alignment: .leading, spacing: 12) {
            if title != nil || icon != nil || badge != nil {
                headerRow
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isObsidian {
                ZStack {
                    shape.fill(PremiumPalette.obsidianTop.opacity(0.72))
                    shape.fill(PremiumPalette.cardRecessed)
                    shape.strokeBorder(rimGrad, lineWidth: 0.65)
                }
            } else {
                ZStack {
                    shape.fill(CyberPalette.obsidian.opacity(0.55))
                    shape.fill(CyberPalette.cardFill)
                    shape.strokeBorder(rimGrad, lineWidth: 0.9)
                }
            }
        }
        .clipShape(shape)
        .rotation3DEffect(.degrees(activeTilt ? tiltX : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
        .rotation3DEffect(.degrees(activeTilt ? tiltY : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78), value: isHovered)
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.22, dampingFraction: 0.80), value: tiltX)
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.22, dampingFraction: 0.80), value: tiltY)
        .onHover { hovering in
            isHovered = hovering
            if !hovering {
                tiltX = 0
                tiltY = 0
            }
        }
        .onContinuousHover { phase in
            guard activeTilt else { return }
            switch phase {
            case .active(let location):
                let nx = max(-1.0, min(1.0, Double((location.x - 220) / 220)))
                let ny = max(-1.0, min(1.0, Double((location.y - 80) / 80)))
                tiltY = nx * 2.8
                tiltX = -ny * 2.8
            case .ended:
                tiltX = 0
                tiltY = 0
            }
        }
    }

    private var headerRow: some View {
        let badgeAccent = effectiveAccent
        return HStack(spacing: 10) {
            if let icon {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isObsidian ? PremiumPalette.cardElevated : badgeAccent.opacity(0.18))
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isObsidian ? PremiumPalette.cardStroke : badgeAccent.opacity(0.45), lineWidth: 0.7)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(badgeAccent)
                }
                .frame(width: 26, height: 26)
            }
            VStack(alignment: .leading, spacing: 1) {
                if let title {
                    Text(title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isObsidian ? PremiumPalette.inkPrimary : Color.white.opacity(0.95))
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(isObsidian ? PremiumPalette.inkSecondary : Color.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let badge {
                CyberStatusChip(text: badge, color: badgeAccent)
            }
        }
    }
}

struct CyberHeroBanner: View {
    let icon: String
    let title: String
    let subtitle: String
    let accent: Color
    let secondaryAccent: Color
    var badge: String? = nil

    @State private var tiltX: Double = 0
    @State private var tiltY: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let orbGrad = LinearGradient(colors: [accent, secondaryAccent], startPoint: .topLeading, endPoint: .bottomTrailing)
        let titleGrad = LinearGradient(colors: [Color.white, accent.opacity(0.92)], startPoint: .leading, endPoint: .trailing)

        HStack(spacing: 15) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(orbGrad)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 1.0)
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 46, height: 46)
            .rotation3DEffect(.degrees(reduceMotion ? 0 : tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.65)
            .rotation3DEffect(.degrees(reduceMotion ? 0 : tiltY), axis: (x: 0, y: 1, z: 0), perspective: 0.65)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(titleGrad)
                    if let badge {
                        CyberStatusChip(text: badge, color: accent)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.66))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background {
            ZStack {
                shape.fill(CyberPalette.obsidian.opacity(0.65))
                shape.fill(
                    LinearGradient(
                        colors: [accent.opacity(0.14), secondaryAccent.opacity(0.08), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                shape.strokeBorder(
                    LinearGradient(
                        colors: [accent.opacity(0.48), secondaryAccent.opacity(0.18), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
        }
        .clipShape(shape)
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.24, dampingFraction: 0.78), value: tiltX)
        .animation(reduceMotion ? nil : .interactiveSpring(response: 0.24, dampingFraction: 0.78), value: tiltY)
        .onContinuousHover { phase in
            guard !reduceMotion else { return }
            switch phase {
            case .active(let location):
                tiltY = max(-1.0, min(1.0, Double((location.x - 160) / 160))) * 6.0
                tiltX = -max(-1.0, min(1.0, Double((location.y - 38) / 38))) * 6.0
            case .ended:
                tiltX = 0
                tiltY = 0
            }
        }
    }
}

struct CyberToggleRow: View {
    let icon: String
    let title: String
    let subtitle: String?
    let accent: Color
    @Binding var isOn: Bool

    init(
        icon: String,
        title: String,
        subtitle: String? = nil,
        accent: Color = CyberPalette.auroraCyan,
        isOn: Binding<Bool>
    ) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.accent = accent
        self._isOn = isOn
    }

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(accent.opacity(isOn ? 0.28 : 0.16))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(accent.opacity(isOn ? 0.55 : 0.30), lineWidth: 0.75)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isOn ? accent : Color.white.opacity(0.84))
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(accent)
        }
    }
}

struct CyberPillButton: View {
    enum Style {
        case primary
        case glass
        case destructive
    }

    let title: String
    let icon: String?
    let accent: Color
    let style: Style
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        _ title: String,
        icon: String? = nil,
        accent: Color = CyberPalette.auroraCyan,
        style: Style = .glass,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.accent = accent
        self.style = style
        self.action = action
    }

    var body: some View {
        let effectiveAccent: Color = style == .destructive ? CyberPalette.neonCoral : accent
        let fgColor: Color = style == .primary ? CyberPalette.obsidian : (isHovered ? effectiveAccent : Color.white.opacity(0.90))
        let scale: CGFloat = (isHovered && !reduceMotion) ? 1.04 : 1.0

        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(fgColor)
            .padding(.horizontal, 13)
            .padding(.vertical, 6.5)
            .background {
                if style == .primary {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [effectiveAccent, CyberPalette.neonMint.opacity(0.88)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                } else {
                    Capsule()
                        .fill(effectiveAccent.opacity(isHovered ? 0.22 : 0.10))
                        .overlay(
                            Capsule().strokeBorder(effectiveAccent.opacity(isHovered ? 0.65 : 0.26), lineWidth: 0.8)
                        )
                }
            }
            .scaleEffect(scale)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: isHovered)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct CyberSidebarItem: View {
    let title: String
    let icon: String
    let accent: Color
    let secondary: Color
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let bgFill: Color = isSelected
            ? accent.opacity(0.18)
            : (isHovered ? Color.white.opacity(0.08) : Color.clear)
        let rimColor: Color = isSelected ? accent.opacity(0.45) : (isHovered ? Color.white.opacity(0.14) : Color.clear)
        let slideX: CGFloat = (isHovered && !isSelected && !reduceMotion) ? 3.0 : 0.0
        let textColor: Color = isSelected ? Color.white : (isHovered ? Color.white.opacity(0.95) : Color.white.opacity(0.74))

        Button(action: action) {
            HStack(spacing: 10) {
                Capsule()
                    .fill(isSelected ? accent : Color.clear)
                    .frame(width: 3, height: 18)

                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [accent, secondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.white.opacity(isSelected ? 0.50 : 0.20), lineWidth: 0.6)
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
                .frame(width: 26, height: 26)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(textColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .padding(.trailing, 10)
            .padding(.leading, 4)
            .background(shape.fill(bgFill))
            .overlay(shape.strokeBorder(rimColor, lineWidth: 0.8))
            .offset(x: slideX)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80), value: isSelected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

/// Pure-SwiftUI frosted obsidian dropdown menu — replaces native blue macOS `NSPopUpButton`
/// and avoids blank popup rendering inside `.rotation3DEffect`.
struct CyberMenuPicker<Selection: Hashable>: View {
    let title: String
    @Binding var selection: Selection
    let options: [(value: Selection, label: String)]
    let accent: Color
    let subtitle: String?

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        _ title: String,
        selection: Binding<Selection>,
        options: [(value: Selection, label: String)],
        accent: Color = CyberPalette.auroraCyan,
        subtitle: String? = nil
    ) {
        self.title = title
        self._selection = selection
        self.options = options
        self.accent = accent
        self.subtitle = subtitle
    }

    private var selectedLabel: String {
        options.first(where: { $0.value == selection })?.label
            ?? options.first?.label
            ?? "Select"
    }

    var body: some View {
        let borderColor: Color = accent.opacity(isHovered ? 0.58 : 0.24)
        let fillColor: Color = isHovered ? Color.white.opacity(0.12) : Color.white.opacity(0.08)

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 12)

            Menu {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Button {
                        selection = option.value
                    } label: {
                        if option.value == selection {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Text(selectedLabel)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(accent)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(fillColor))
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: 0.85))
                .contentShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { hovering in
                isHovered = hovering
            }
            .animation(reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.78), value: isHovered)
        }
    }
}

/// Pure-SwiftUI neon-glass segmented pill selector replacing default grey macOS `.segmented`.
struct CyberSegmentedPicker<Selection: Hashable>: View {
    @Binding var selection: Selection
    let options: [(value: Selection, label: String)]
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace

    init(
        selection: Binding<Selection>,
        options: [(value: Selection, label: String)],
        accent: Color = CyberPalette.auroraCyan
    ) {
        self._selection = selection
        self.options = options
        self.accent = accent
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let isSelected = option.value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.78)) {
                        selection = option.value
                    }
                } label: {
                    Text(option.label)
                        .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.68))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(accent.opacity(0.28))
                                    .overlay(
                                        Capsule().strokeBorder(accent.opacity(0.65), lineWidth: 0.85)
                                    )
                                    .matchedGeometryEffect(id: "cyber-segment-pill", in: pillNamespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(CyberPalette.obsidian.opacity(0.75)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
    }
}
