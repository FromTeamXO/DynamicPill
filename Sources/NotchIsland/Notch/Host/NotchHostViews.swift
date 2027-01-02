import AppKit
import Combine
import os
import SwiftUI
import UniformTypeIdentifiers

final class NotchCapsulePanel: NSPanel {
    var onContextMenu: ((NSEvent) -> Void)?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        let isRightClick = event.type == .rightMouseDown
        let isControlLeftClick = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
        if isRightClick || isControlLeftClick {
            onContextMenu?(event)
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class NotchMenuActionTarget: NSObject {
    private let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init()
    }

    @objc func invoke() {
        handler()
    }
}

final class NotchExpandedPanel: NSPanel {
    var allowKeyFocus = true
    override var canBecomeKey: Bool { allowKeyFocus }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ExpandedRevealState: ObservableObject {
    @Published var isRevealed = true
    @Published var isAppsDockOpen = false
    @Published var phase: NotchPhase = .closed
}

struct ResizableExpandedPanelView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var revealState: ExpandedRevealState
    let levels: MusicLevels
    let pinTray: () -> Void
    let onCloseHost: () -> Void
    let onToggleAppsDock: () -> Void
    let onExpandFromPeek: (ActivityTab?) -> Void
    let onPeekIdealHeightChange: (CGFloat) -> Void
    let onIdealHeightChange: (CGFloat) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        model: ActivityModel,
        levels: MusicLevels,
        revealState: ExpandedRevealState,
        pinTray: @escaping () -> Void,
        onCloseHost: @escaping () -> Void,
        onToggleAppsDock: @escaping () -> Void,
        onExpandFromPeek: @escaping (ActivityTab?) -> Void,
        onPeekIdealHeightChange: @escaping (CGFloat) -> Void,
        onIdealHeightChange: @escaping (CGFloat) -> Void
    ) {
        self.model = model
        self.workspace = model.workspace
        self.revealState = revealState
        self.levels = levels
        self.pinTray = pinTray
        self.onCloseHost = onCloseHost
        self.onToggleAppsDock = onToggleAppsDock
        self.onExpandFromPeek = onExpandFromPeek
        self.onPeekIdealHeightChange = onPeekIdealHeightChange
        self.onIdealHeightChange = onIdealHeightChange
    }

    var body: some View {
        let width = CGFloat(workspace.panelWidth)
        let minHeight = CGFloat(workspace.panelHeight)
        ZStack(alignment: .top) {
            if revealState.phase == .peeking {
                NotchLiveGlanceView(
                    model: model,
                    maxWidth: width,
                    onExpand: onExpandFromPeek,
                    onIdealHeightChange: onPeekIdealHeightChange
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            } else {
                ActivityPanel(
                    model: model,
                    levels: levels,
                    panelWidth: width,
                    isAppsDockOpen: revealState.isAppsDockOpen,
                    pinTray: pinTray,
                    onCloseHost: onCloseHost,
                    onToggleAppsDock: onToggleAppsDock,
                    onIdealHeightChange: onIdealHeightChange
                )
                .frame(width: width)
                .frame(minHeight: minHeight, alignment: .top)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(revealState.isRevealed ? 1 : 0)
        .scaleEffect(x: revealState.isRevealed ? 1 : 0.94, y: revealState.isRevealed ? 1 : 0.89, anchor: .top)
        .offset(y: revealState.isRevealed ? 0 : -6)
    }
}

struct NotchCapsuleView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var workspace: WorkspacePreferences
    @ObservedObject var levels: MusicLevels
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    let display: DisplayInfo
    let onToggle: () -> Void
    let onDropURLs: ([URL]) -> Void
    let onDragEntered: () -> Void
    let onHoverChanged: (Bool) -> Void

    @State private var isDropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let metrics = DeviceDisplayProfile.resolveMetrics(
            for: display,
            mode: workspace.deviceProfilePreset,
            override: workspace.override(for: display.id),
            defaultWingPadding: workspace.notchWingPadding,
            defaultMaxWidth: workspace.notchMaxWidth,
            defaultCapsuleHeight: workspace.capsuleHeight,
            defaultCornerRadius: workspace.capsuleCornerRadius,
            defaultFloatingTopInset: workspace.floatingTopInset
        )
        let active = WorkspaceActionRegistry.activeModules(for: model).subtracting([.power])
        let candidates = workspace.visibleCompactModules(active: active).filter { $0 != .power }
        let visible = Array(candidates.prefix(4))
        let overflowCount = max(0, candidates.count - visible.count)

        let noticeToShow: BriefStatus? = {
            guard let notice = model.compact.notice,
                  model.workspace.shouldShowTransientAlert(
                      for: .systemHUD,
                      isFullscreenHidden: model.isFullscreenHidden,
                      isDragActive: model.isDragActive,
                      isCommandEntryActive: model.isCommandEntryActive
                  ) else { return nil }
            return notice
        }()
        let hudStyle = model.workspace.altHUDStyle

        HStack(spacing: 8) {
            if let notice = noticeToShow, hudStyle == .circularGauge {
                let fraction = hudFraction(from: notice.text)
                ZStack {
                    Circle().stroke(.white.opacity(0.22), lineWidth: 2)
                    if let fraction {
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(notice.color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Image(systemName: notice.symbol)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(notice.color)
                }
                .frame(width: 20, height: 20)
                if !notice.text.isEmpty {
                    Text(notice.text)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
            } else if visible.isEmpty {
                HStack(spacing: 6) {
                    if isDropTargeted {
                        Circle()
                            .fill(.white.opacity(0.95))
                            .frame(width: 5, height: 5)
                    } else {
                        IdleNotchAnimationView(
                            spec: idleAnimation.spec,
                            isActive: !model.isFullscreenHidden && !isDropTargeted,
                            size: 16
                        )
                    }
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(isDropTargeted ? 0.95 : 0.42))
                }
            } else {
                ForEach(visible, id: \.self) { id in
                    indicator(for: id, isActive: active.contains(id))
                }
                if overflowCount > 0 {
                    Text("+\(overflowCount)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            if model.meetingKit.isCameraActive {
                Circle()
                    .fill(Color.green)
                    .frame(width: 5.5, height: 5.5)
                    .accessibilityLabel("Camera active")
            }
            if model.meetingKit.isMicMuted {
                Image(systemName: "mic.slash.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.red)
                    .accessibilityLabel("Microphone muted")
            } else if model.meetingKit.isMicActive {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 5.5, height: 5.5)
                    .accessibilityLabel("Microphone active")
            }
            if model.volumes.latestAlert != nil {
                Image(systemName: "externaldrive.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.cyan)
                    .accessibilityLabel("External volume mounted")
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if let notice = noticeToShow, hudStyle == .edgeBar {
                let fraction = hudFraction(from: notice.text) ?? 1.0
                GeometryReader { geo in
                    Capsule(style: .continuous)
                        .fill(.white.opacity(0.18))
                        .overlay(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(notice.color)
                                .frame(width: max(4, geo.size.width * fraction))
                        }
                }
                .frame(height: 3)
                .padding(.horizontal, 14)
                .padding(.bottom, 3)
                .transition(.opacity)
            }
        }
        .background(
            Group {
                if metrics.hasNotch {
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: metrics.cornerRadius,
                        bottomTrailingRadius: metrics.cornerRadius,
                        topTrailingRadius: 0,
                        style: .continuous
                    )
                    .fill(.black)
                } else {
                    RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                        .fill(.black.opacity(0.92))
                        .overlay(
                            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                                .strokeBorder(.white.opacity(isDropTargeted ? 0.65 : 0.16), lineWidth: isDropTargeted ? 1.5 : 0.7)
                        )
                }
            }
        )
        .contentShape(Rectangle())
        .onHover { hovering in onHoverChanged(hovering) }
        .onTapGesture { onToggle() }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            model.isDragActive = true
            guard !providers.isEmpty else {
                model.isDragActive = false
                return false
            }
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
                MainActor.assumeIsolated {
                    model.isDragActive = false
                    if !urls.isEmpty {
                        onDropURLs(urls)
                    }
                }
            }
            return true
        }
        .onChange(of: isDropTargeted) { _, targeted in
            model.isDragActive = targeted
            if targeted { onDragEntered() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(visible.isEmpty ? "Dynamic Pill" : visible.map(\.title).joined(separator: ", "))
        .accessibilityHint("Click to open the Dynamic Pill workspace")
        .animation(NotchAnimationTokens.animation(NotchAnimationTokens.hudTransition, reducedMotion: reduceMotion), value: visible)
    }

    private func hudFraction(from text: String) -> CGFloat? {
        if text.lowercased() == "muted" { return 0 }
        let digits = text.filter { $0.isNumber }
        guard let value = Double(digits) else { return nil }
        return CGFloat(min(1, max(0, value / 100.0)))
    }

    @ViewBuilder
    private func indicator(for id: WorkspaceModuleID, isActive: Bool) -> some View {
        switch id {
        case .music:
            HStack(spacing: 4) {
                if isActive {
                    WaveformView(bars: levels.bars, compact: true, height: 12, width: 1.6)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
                if model.workspace.compactLayout == .singleMain, isActive, !model.media.state.title.isEmpty {
                    Text(model.media.state.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        case .clock:
            HStack(spacing: 3) {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? .orange : .white.opacity(0.65))
                if let text = model.clock.current?.text {
                    Text(text)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
        case .fileTray:
            HStack(spacing: 3) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActive ? .cyan : .white.opacity(0.65))
                if !model.tray.items.isEmpty {
                    Text("\(model.tray.items.count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        case .power:
            HStack(spacing: 3) {
                Image(systemName: model.battery.onExternalPower ? "battery.100.bolt" : "battery.75")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(model.battery.percentage <= 20 ? .red : .green)
                if model.battery.hasBattery {
                    Text("\(model.battery.percentage)%")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
        case .lyrics:
            Image(systemName: "quote.bubble.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isActive ? .mint : .white.opacity(0.65))
        case .systemHUD:
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}
