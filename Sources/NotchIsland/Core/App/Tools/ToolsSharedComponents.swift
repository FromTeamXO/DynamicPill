import SwiftUI

// MARK: - Shared Obsidian Titanium Components

func compactTokens(_ count: Int) -> String {
    if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
    if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000.0) }
    return "\(count)"
}

func statusPill(text: String, tint: Color) -> some View {
    Text(text)
        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.8)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.12))
                .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
        )
        .lineLimit(1)
}

func errorCaption(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 9.5, weight: .medium, design: .rounded))
        .foregroundStyle(PremiumPalette.rose)
        .lineLimit(2)
}

@MainActor
func onboardingCard(symbol: String, tint: Color, title: String, detail: String, actionTitle: String, action: @escaping () -> Void) -> some View {
    VStack(spacing: 10) {
        ZStack {
            Circle().fill(tint.opacity(0.14))
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: 48, height: 48)

        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)
            Text(detail)
                .font(.system(size: 10, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
                .multilineTextAlignment(.center)
        }

        ToolActionButton(title: actionTitle, symbol: "checkmark", tint: PremiumPalette.pearl, isProminent: true, action: action)
    }
    .frame(maxWidth: .infinity)
    .padding(14)
    .background { ObsidianCardSurface(tint: tint, cornerRadius: 15) }
}

func emptyPlaceholder(symbol: String, text: String) -> some View {
    HStack(spacing: 8) {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PremiumPalette.inkTertiary)
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(PremiumPalette.inkSecondary)
        Spacer(minLength: 0)
    }
    .padding(12)
    .background { ObsidianCardSurface(cornerRadius: 12) }
}

struct KeycapView: View {
    let label: String
    var large: Bool = false

    var body: some View {
        Text(label)
            .font(.system(size: large ? 15 : 10, weight: .semibold, design: .rounded))
            .foregroundStyle(PremiumPalette.inkPrimary)
            .frame(minWidth: large ? 36 : 22, minHeight: large ? 34 : 20)
            .background(
                RoundedRectangle(cornerRadius: large ? 8 : 5, style: .continuous)
                    .fill(PremiumPalette.cardElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: large ? 8 : 5, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.28), Color.white.opacity(0.08)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.7
                            )
                    )
            )
    }
}

struct ToolPillButton: View {
    let title: String
    let tint: Color
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: isActive ? .semibold : .medium, design: .rounded))
                .foregroundStyle(isActive ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(isActive ? tint.opacity(0.20) : PremiumPalette.cardRecessed)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(isActive ? tint.opacity(0.45) : PremiumPalette.cardStroke, lineWidth: 0.55)
                        )
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

struct ToolActionButton: View {
    let title: String
    let symbol: String
    let tint: Color
    var isProminent: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5.5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isProminent ? PremiumPalette.obsidianBottom : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(isProminent ? tint : PremiumPalette.cardRecessed)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isProminent ? tint.opacity(0.85) : PremiumPalette.cardStroke, lineWidth: 0.55)
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

struct IconCircleButton: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(PremiumPalette.cardRecessed)
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(help)
    }
}

struct StepperButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.8, weight: .bold))
                .foregroundStyle(PremiumPalette.inkPrimary)
                .frame(width: 19, height: 19)
                .background(
                    Circle()
                        .fill(PremiumPalette.cardRecessed)
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}
