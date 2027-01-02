import SwiftUI

struct SettingsActionsPane: View {
    @ObservedObject var model: ActivityModel
    @State private var query = ""

    private var actions: [WorkspaceAction] {
        let callbacks = WorkspaceActionRegistry.HostCallbacks(
            openPanel: { model.onOpenCommandPalette?() },
            openTab: { tab in model.selectTab(tab) },
            openSettings: { SettingsWindow.shared.show(model, initialPane: .general) },
            openBattery: { SettingsWindow.shared.show(model, initialPane: .powerAudio) }
        )
        let all = WorkspaceActionRegistry.actions(for: model, host: callbacks)
        return WorkspaceActionRegistry.filter(actions: all, query: query)
    }

    var body: some View {
        CyberHeroBanner(
            icon: "magnifyingglass",
            title: "Quick Actions",
            subtitle: "Search and run every Dynamic Pill command without memorizing shortcuts.",
            accent: CyberPalette.neonSky,
            secondaryAccent: CyberPalette.auroraViolet
        )

        CyberGlassCard(accent: CyberPalette.neonSky) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(CyberPalette.neonSky)
                TextField("Search actions, tools, snippets, pinned apps…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color.white.opacity(0.50))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.06), in: Capsule())
            .overlay(Capsule().strokeBorder(CyberPalette.neonSky.opacity(0.32), lineWidth: 0.8))

            Text("Every action is clickable right here — shortcut \(model.workspace.commandPaletteShortcut.displayString) is purely optional.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))
        }

        CyberGlassCard(
            title: "Available Actions",
            icon: "bolt.fill",
            accent: CyberPalette.auroraCyan,
            badge: "\(actions.count)"
        ) {
            if actions.isEmpty {
                Text("No matching actions.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                ForEach(actions) { action in
                    CyberActionRow(action: action)
                }
            }
        }
    }
}

private struct CyberActionRow: View {
    let action: WorkspaceAction
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let iconColor: Color = action.isEnabled ? CyberPalette.auroraCyan : Color.white.opacity(0.35)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        Button {
            action.handler()
        } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(iconColor.opacity(isHovering && action.isEnabled ? 0.22 : 0.12))
                    Image(systemName: action.systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(iconColor)
                }
                .frame(width: 26, height: 26)

                VStack(alignment: .leading, spacing: 1) {
                    Text(action.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(action.isEnabled ? Color.white.opacity(0.95) : Color.white.opacity(0.46))
                        .lineLimit(1)
                    if let detail = action.isEnabled ? action.subtitle : (action.disabledReason ?? action.subtitle) {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(action.isEnabled ? Color.white.opacity(0.56) : CyberPalette.neonAmber.opacity(0.86))
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let module = action.moduleID {
                    CyberStatusChip(text: module.title, color: CyberPalette.neonSky)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(shape.fill(isHovering && action.isEnabled ? Color.white.opacity(0.08) : Color.clear))
            .overlay(shape.strokeBorder(isHovering && action.isEnabled ? CyberPalette.auroraCyan.opacity(0.32) : Color.clear, lineWidth: 0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!action.isEnabled)
        .onHover { hovering in
            if reduceMotion {
                isHovering = hovering
            } else {
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovering = hovering
                }
            }
        }
    }
}
