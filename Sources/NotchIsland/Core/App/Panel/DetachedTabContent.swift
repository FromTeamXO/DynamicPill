import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

struct DetachedTabContent: View {
    let tab: ActivityTab
    @ObservedObject var model: ActivityModel
    @ObservedObject var localization: LocalizationSettings
    @ObservedObject var levels: MusicLevels
    let pinTray: () -> Void
    let onReattach: () -> Void
    @State private var targeted = false

    init(
        tab: ActivityTab,
        model: ActivityModel,
        levels: MusicLevels,
        pinTray: @escaping () -> Void,
        onReattach: @escaping () -> Void
    ) {
        self.tab = tab
        self.model = model
        self.localization = model.localization
        self.levels = levels
        self.pinTray = pinTray
        self.onReattach = onReattach
    }

    var body: some View {
        let headerTitle = tab == .music ? model.media.activeTabLabel : localization.tr(tab.title)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label(headerTitle, systemImage: tab.symbol)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button("Re-attach") {
                    onReattach()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .accessibilityLabel("Re-attach \(headerTitle) tab")
            }
            .padding(.bottom, 10)

            switch tab {
            case .music:
                PlayerSection(
                    mediaController: model.media,
                    levels: levels,
                    lyrics: model.lyrics,
                    lyricsEnabled: model.lyricsEnabled,
                    onToggleLyrics: { model.toggleLyrics() }
                )
            case .fileTray:
                FileSection(
                    model: model,
                    trayManager: model.tray,
                    airDrop: model.airDrop,
                    receipts: model.receipts,
                    clipboard: model.clipboard,
                    snippets: model.snippets,
                    targeted: targeted,
                    pinTray: pinTray
                )
                .padding(14)
                .background(cardBackground)
            case .clock:
                ClockSection(clock: model.clock, controls: model.clockControls)
                    .padding(14)
                    .background(cardBackground)
            case .tools:
                ToolsTabView(model: model)
                    .padding(12)
                    .background(cardBackground)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(width: 358)
        .background { FrostedSurface(cornerRadius: 24) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            guard tab == .fileTray, !providers.isEmpty else { return false }
            pinTray()
            let group = DispatchGroup()
            let collected = OSAllocatedUnfairLock(initialState: [URL?](repeating: nil, count: providers.count))
            for (index, provider) in providers.enumerated() {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    defer { group.leave() }
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                    collected.withLock { $0[index] = url }
                }
            }
            group.notify(queue: .main) {
                let urls = collected.withLock { $0.compactMap { $0 } }
                guard !urls.isEmpty else { return }
                MainActor.assumeIsolated {
                    _ = model.tray.addFiles(urls: urls)
                }
            }
            return true
        }
        .environment(\.colorScheme, .dark)
        .focusEffectDisabled()
    }

    private var cardBackground: some View {
        ObsidianCardSurface(cornerRadius: 20)
    }
}
