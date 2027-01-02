import AppKit
import SwiftUI

struct FrostedSurface: View {
    var tint: Color? = nil
    var cornerRadius: CGFloat = 28

    var body: some View {
        ObsidianTitaniumSurface(
            tint: tint,
            tintStrength: 0.18,
            cornerRadius: cornerRadius,
            lineWidth: 0.65
        )
    }
}
// Only this container observes frame progress. Its scroll content keeps
// the same identity and layout while the clipping edge moves.
struct LyricsDrawer<Content: View>: View {
    @ObservedObject var motion: LyricsDrawerMotion
    let isOpen: Bool
    @State private var screenHeight: CGFloat?
    @ViewBuilder let content: (CGFloat) -> Content

    init(
        motion: LyricsDrawerMotion,
        isOpen: Bool,
        @ViewBuilder content: @escaping (CGFloat) -> Content
    ) {
        self.motion = motion
        self.isOpen = isOpen
        self.content = content
    }

    var body: some View {
        let progress = CGFloat(motion.progress)
        if isOpen || progress > 0 {
            let visible = screenHeight ?? NSScreen.main?.visibleFrame.height ?? 900
            let drawerHeight = min(max(round(visible - 320), 340), 470)
            let height = drawerHeight + 29
            content(drawerHeight)
                .background(WindowScreenObserver { screenHeight = $0 }.allowsHitTesting(false).accessibilityHidden(true))
                .frame(height: height, alignment: .top)
                .offset(y: -16 * (1 - progress))
                .opacity(Double(progress * (2 - progress)))
                .frame(height: height * progress, alignment: .top)
                .clipped()
                .allowsHitTesting(isOpen)
                .transition(.identity)
        }
    }
}
struct PanelTopHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
struct PanelBodyHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
struct SensorLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.foregroundStyle(.green); configuration.title }
    }
}
struct HeaderIconButton: View {
    let symbol: String
    let baseTint: Color
    let hoverTint: Color
    let isActive: Bool
    var badgeColor: Color? = nil
    let rotateOnHover: Bool
    let help: String
    let action: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        symbol: String,
        baseTint: Color,
        hoverTint: Color,
        isActive: Bool,
        badgeColor: Color? = nil,
        rotateOnHover: Bool,
        help: String,
        action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.baseTint = baseTint
        self.hoverTint = hoverTint
        self.isActive = isActive
        self.badgeColor = badgeColor
        self.rotateOnHover = rotateOnHover
        self.help = help
        self.action = action
    }

    var body: some View {
        let tint = hovering ? hoverTint : baseTint
        let bgFill: Color = {
            if isActive {
                return baseTint.opacity(hovering ? 0.22 : 0.14)
            }
            if hovering {
                return hoverTint == PremiumPalette.pearl ? PremiumPalette.cardElevated : hoverTint.opacity(0.18)
            }
            return PremiumPalette.cardRecessed
        }()
        let borderColor: Color = {
            if isActive {
                return baseTint.opacity(hovering ? 0.45 : 0.34)
            }
            if hovering {
                return hoverTint.opacity(0.42)
            }
            return PremiumPalette.cardStroke
        }()
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .rotationEffect(.degrees(rotateOnHover && hovering && !reduceMotion ? 90 : 0))
                .frame(width: 26, height: 26)
                .background(bgFill, in: Circle())
                .overlay(
                    Circle().strokeBorder(borderColor, lineWidth: 0.55)
                )
                .overlay(alignment: .topTrailing) {
                    if let badgeColor {
                        Circle()
                            .fill(badgeColor)
                            .frame(width: 6, height: 6)
                            .offset(x: 1, y: -1)
                    }
                }
                .scaleEffect(hovering && !reduceMotion ? 1.07 : 1.0)
        }
        .buttonStyle(PressStyle())
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78), value: hovering)
        .help(help)
        .accessibilityLabel(help)
    }
}
struct FavoriteTrackButton: View {
    let isFavorited: Bool
    let sourceName: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isFavorited: Bool, sourceName: String, action: @escaping () -> Void) {
        self.isFavorited = isFavorited
        self.sourceName = sourceName
        self.action = action
    }

    var body: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            action()
        } label: {
            Image(systemName: isFavorited ? "heart.fill" : "heart")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isFavorited || hovering ? PremiumPalette.rose : PremiumPalette.inkSecondary)
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(
                        isFavorited
                            ? PremiumPalette.rose.opacity(0.16)
                            : (hovering ? PremiumPalette.rose.opacity(0.12) : PremiumPalette.cardRecessed)
                    )
                )
                .overlay(
                    Circle().strokeBorder(
                        isFavorited || hovering ? PremiumPalette.rose.opacity(0.42) : PremiumPalette.cardStroke,
                        lineWidth: 0.55
                    )
                )
                .scaleEffect(hovering && !reduceMotion ? 1.08 : 1.0)
        }
        .buttonStyle(PressStyle())
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.74), value: hovering)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.68), value: isFavorited)
        .help(isFavorited ? "Remove from Favorites" : (sourceName.isEmpty ? "Favorite Track" : "Favorite in \(sourceName)"))
        .accessibilityLabel(isFavorited ? "Remove Favorite" : "Favorite Track")
    }
}
struct LyricsToggleButton: View {
    @ObservedObject var lyrics: LyricsController
    let accentColor: Color
    let onToggle: (() -> Void)?

    var body: some View {
        let calmAccent = PremiumPalette.calmAccent(from: accentColor)
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            onToggle?()
        } label: {
            Image(systemName: lyrics.isPanelOpen ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(lyrics.isPanelOpen ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                .frame(width: 28, height: 28)
                .background {
                    Circle()
                        .fill(lyrics.isPanelOpen ? calmAccent.opacity(0.28) : PremiumPalette.cardRecessed)
                        .overlay(
                            Circle().strokeBorder(
                                lyrics.isPanelOpen ? calmAccent.opacity(0.48) : PremiumPalette.cardStroke,
                                lineWidth: 0.55
                            )
                        )
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(lyrics.isPanelOpen ? "Hide synchronized lyrics" : "Show synchronized lyrics")
        .accessibilityLabel(lyrics.isPanelOpen ? "Hide lyrics" : "Show lyrics")
    }
}
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Response(label: configuration.label, pressed: configuration.isPressed)
    }

    private struct Response: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            label
                .contentShape(Rectangle())
                .scaleEffect(reduceMotion ? 1 : pressed ? 0.965 : hovering && enabled ? 1.025 : 1)
                .brightness(enabled && hovering ? 0.07 : 0)
                .opacity(pressed ? 0.8 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: hovering)
                .animation(reduceMotion ? nil : .smooth(duration: pressed ? 0.13 : 0.24), value: pressed)
                .onHover { hovering = $0 }
        }
    }
}
struct SharePickerButton: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 16, height: 14))
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share")
        button.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        button.target = context.coordinator
        button.action = #selector(Coordinator.openPicker(_:))
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.url = url
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject {
        var url: URL
        init(url: URL) { self.url = url }

        @MainActor @objc func openPicker(_ sender: NSButton) {
            let picker = NSSharingServicePicker(items: [url])
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
