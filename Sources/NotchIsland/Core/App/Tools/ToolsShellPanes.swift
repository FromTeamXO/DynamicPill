import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 18. Menu Bar Hide

struct MenuBarHideToolPane: View {
    @ObservedObject var menuBarSeparator: MenuBarSeparatorController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Visual mini menu-bar diagram
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    if !menuBarSeparator.iconsHidden {
                        HStack(spacing: 5) {
                            Image(systemName: "wifi")
                            Image(systemName: "battery.100")
                            Image(systemName: "cloud")
                        }
                        .font(.system(size: 9.5))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    } else {
                        Text("hidden")
                            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.05)))
                    }
                    Rectangle()
                        .fill(PremiumPalette.pearl.opacity(0.5))
                        .frame(width: 1.2, height: 14)
                    Image(systemName: menuBarSeparator.iconsHidden ? "chevron.left" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(PremiumPalette.pearl)
                    Spacer()
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    Text("9:41")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(PremiumPalette.obsidianBottom.opacity(0.8))
                        .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.6))
                )

                Text("Hold ⌘ and drag icons left of the | divider.")
                    .font(.system(size: 9.2, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .padding(11)
            .background { ObsidianCardSurface(cornerRadius: 14) }

            HStack {
                Text("Enable Separator")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                Spacer()
                Toggle(
                    "Enable Separator",
                    isOn: Binding(get: { menuBarSeparator.isEnabled }, set: { menuBarSeparator.setEnabled($0) })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            if menuBarSeparator.isEnabled {
                ToolActionButton(
                    title: menuBarSeparator.iconsHidden ? "Show Left Icons" : "Hide Left Icons",
                    symbol: menuBarSeparator.iconsHidden ? "chevron.right" : "chevron.left",
                    tint: PremiumPalette.pearl,
                    isProminent: true
                ) {
                    menuBarSeparator.toggleHidden()
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("AUTO-REHIDE")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .tracking(0.65)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    HStack(spacing: 4.5) {
                        ForEach(MenuBarSeparatorController.autoRehidePresets, id: \.self) { seconds in
                            ToolPillButton(
                                title: seconds == 0 ? "Off" : "\(seconds)s",
                                tint: PremiumPalette.sage,
                                isActive: menuBarSeparator.autoRehideSeconds == seconds
                            ) {
                                menuBarSeparator.setAutoRehideSeconds(seconds)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background { ObsidianCardSurface(cornerRadius: 12) }
            }
        }
    }
}

// MARK: - 19. Idle Animation Stage

struct IdleAnimToolPane: View {
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    private let presetStyles: [IdleAnimationSpec.Style] = [.dot, .pulse, .orbit, .wave]

    var body: some View {
        VStack(spacing: 10) {
            // Centered resting-notch live preview stage
            VStack(spacing: 9) {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(Color.black)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                        )
                    IdleNotchAnimationView(spec: idleAnimation.spec, isActive: true, size: 18)
                }
                .frame(width: 96, height: 34)

                VStack(spacing: 1.5) {
                    Text(idleAnimation.spec.name)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text("\(idleAnimation.spec.style.rawValue.capitalized) · \(String(format: "%.1fs cycle", idleAnimation.spec.periodSeconds))")
                        .font(.system(size: 9.2, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background { ObsidianCardSurface(tint: PremiumPalette.champagne, cornerRadius: 15) }

            HStack(spacing: 6) {
                ForEach(presetStyles, id: \.self) { style in
                    let active = idleAnimation.spec.style == style
                    Button {
                        let next = IdleAnimationSpec(
                            name: "Calm \(style.rawValue.capitalized)",
                            style: style,
                            colorHex: idleAnimation.spec.colorHex,
                            periodSeconds: style == .dot ? 3.2 : 2.6,
                            dotCount: style == .wave ? 5 : (style == .orbit ? 3 : 1)
                        )
                        if let data = try? JSONEncoder().encode(next) {
                            _ = idleAnimation.importJSON(data: data, fileName: "\(style.rawValue).json")
                        }
                    } label: {
                        VStack(spacing: 5) {
                            IdleNotchAnimationView(
                                spec: IdleAnimationSpec(name: style.rawValue, style: style, colorHex: idleAnimation.spec.colorHex, periodSeconds: 2.6, dotCount: style == .wave ? 5 : 3),
                                isActive: false,
                                size: 13
                            )
                            Text(style.rawValue.capitalized)
                                .font(.system(size: 9.2, weight: active ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(active ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            ObsidianCardSurface(tint: active ? PremiumPalette.champagne : nil, elevated: active, cornerRadius: 11)
                        }
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            if let error = idleAnimation.lastError, !error.isEmpty {
                errorCaption(error)
            }

            HStack(spacing: 6) {
                ToolActionButton(title: "Import JSON / Lottie…", symbol: "square.and.arrow.down", tint: PremiumPalette.pearl, isProminent: true) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = idleAnimation.importFile(url: url)
                    }
                }
                ToolActionButton(title: "Reset", symbol: "arrow.counterclockwise", tint: PremiumPalette.inkSecondary) {
                    idleAnimation.reset()
                }
            }
        }
    }
}
