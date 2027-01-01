import AppKit
import SwiftUI

private final class PinnedAppsSideDockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a reusable borderless glass Side-Dock that springs out to the right
/// (or flips left if constrained) of the expanded Dynamic Island with a one-shot
/// luminous junction splash arc. Zero `.blur()`, zero `CIFilter`, 0% idle CPU when hidden.
@MainActor
final class PinnedAppsSideDockController: NSObject {
    nonisolated(unsafe) private var panel: PinnedAppsSideDockPanel?
    private let state = PinnedAppsSideDockState()
    private var onLaunchHandler: (@MainActor (PinnedApp) -> Void)?
    private var onAddAppsHandler: (@MainActor () -> Void)?
    private var hideTask: Task<Void, Never>?

    var isVisible: Bool {
        panel?.isVisible == true
    }

    var currentFrame: CGRect? {
        isVisible ? panel?.frame : nil
    }

    deinit {
        hideTask?.cancel()
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                existing.orderOut(nil)
            }
        } else {
            DispatchQueue.main.async {
                existing.orderOut(nil)
            }
        }
    }

    func show(
        apps: [PinnedApp],
        islandFrame: CGRect,
        on display: DisplayInfo,
        onLaunch: @escaping @MainActor (PinnedApp) -> Void,
        onAddApps: @escaping @MainActor () -> Void
    ) {
        hideTask?.cancel()
        hideTask = nil
        onLaunchHandler = onLaunch
        onAddAppsHandler = onAddApps

        state.apps = apps
        let layout = computeFrame(appsCount: apps.count, islandFrame: islandFrame, on: display)
        state.placedOnLeft = layout.placedOnLeft

        let targetPanel = ensurePanel(frame: layout.frame)
        if targetPanel.frame != layout.frame {
            targetPanel.setFrame(layout.frame, display: true)
        }

        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !targetPanel.isVisible {
            state.isPresented = reduced
            state.splashToken &+= 1
            targetPanel.orderFrontRegardless()
            if !reduced {
                Task { @MainActor [weak self] in
                    self?.state.isPresented = true
                }
            }
        } else if !state.isPresented {
            state.splashToken &+= 1
            state.isPresented = true
        }
    }

    func update(apps: [PinnedApp], islandFrame: CGRect, on display: DisplayInfo) {
        guard isVisible, let panel else { return }
        state.apps = apps
        let layout = computeFrame(appsCount: apps.count, islandFrame: islandFrame, on: display)
        state.placedOnLeft = layout.placedOnLeft
        if panel.frame != layout.frame {
            panel.setFrame(layout.frame, display: true)
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        guard let panel, panel.isVisible else {
            state.isPresented = false
            return
        }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduced {
            state.isPresented = false
            panel.orderOut(nil)
            return
        }
        state.isPresented = false
        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled, let self, !self.state.isPresented else { return }
            self.panel?.orderOut(nil)
            self.hideTask = nil
        }
    }

    private func computeFrame(appsCount: Int, islandFrame: CGRect, on display: DisplayInfo) -> (frame: CGRect, placedOnLeft: Bool) {
        let columns = appsCount >= 5 ? 2 : 1
        let width: CGFloat = columns == 2 ? 104 : 58
        let rows = appsCount == 0 ? 0 : Int(ceil(Double(appsCount) / Double(columns)))
        let appsHeight = CGFloat(rows) * 40 + (rows > 0 ? 6 : 0)
        let height = max(62, min(display.visibleFrame.height - 40, appsHeight + 48))

        let gap: CGFloat = 8
        let rightCandidate = islandFrame.maxX + gap
        let placedOnLeft = rightCandidate + width > display.visibleFrame.maxX - 8
        let x: CGFloat = placedOnLeft
            ? max(display.visibleFrame.minX + 8, islandFrame.minX - width - gap)
            : rightCandidate
        let y = max(display.visibleFrame.minY + 8, islandFrame.maxY - height)
        return (CGRect(x: x.rounded(), y: y.rounded(), width: width, height: height), placedOnLeft)
    }

    private func ensurePanel(frame: CGRect) -> PinnedAppsSideDockPanel {
        if let panel { return panel }
        let newPanel = PinnedAppsSideDockPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = false
        newPanel.ignoresMouseEvents = false
        newPanel.isMovable = false
        newPanel.hidesOnDeactivate = false
        newPanel.isReleasedWhenClosed = false
        newPanel.level = .popUpMenu
        newPanel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]

        let root = PinnedAppsSideDockView(
            state: state,
            onLaunch: { [weak self] app in self?.onLaunchHandler?(app) },
            onAddApps: { [weak self] in self?.onAddAppsHandler?() }
        )
        newPanel.contentView = NSHostingView(rootView: root)
        self.panel = newPanel
        return newPanel
    }
}

@MainActor
private final class PinnedAppsSideDockState: ObservableObject {
    @Published var apps: [PinnedApp] = []
    @Published var isPresented = false
    @Published var placedOnLeft = false
    @Published var splashToken = 0
}

private struct PinnedAppsSideDockView: View {
    @ObservedObject var state: PinnedAppsSideDockState
    let onLaunch: (PinnedApp) -> Void
    let onAddApps: () -> Void
    @State private var splashProgress: CGFloat = 1.0
    @State private var splashActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let columns = state.apps.count >= 5 ? 2 : 1
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let anchor: UnitPoint = state.placedOnLeft ? .trailing : .leading
        let slideOffset: CGFloat = state.placedOnLeft ? 12 : -12

        VStack(spacing: 6) {
            if !state.apps.isEmpty {
                let gridItems = Array(repeating: GridItem(.fixed(36), spacing: 6), count: columns)
                LazyVGrid(columns: gridItems, spacing: 6) {
                    ForEach(state.apps) { app in
                        SideDockAppIconButton(app: app, onLaunch: { onLaunch(app) })
                    }
                }
                Divider()
                    .overlay(Color.white.opacity(0.14))
                    .padding(.horizontal, 6)
            }

            SideDockAddButton(onTap: onAddApps)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Color(red: 0.05, green: 0.06, blue: 0.09).opacity(0.76)))
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.32),
                                Color(red: 0.0, green: 0.94, blue: 1.0).opacity(0.18),
                                Color.white.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                )
        }
        .overlay {
            // One-shot luminous junction splash arc along the inner edge facing the island.
            if splashActive && !reduceMotion {
                JunctionSplashArc(
                    progress: splashProgress,
                    onRightEdge: state.placedOnLeft
                )
                .allowsHitTesting(false)
            }
        }
        .clipShape(shape)
        .contentShape(shape)
        .opacity(state.isPresented || reduceMotion ? 1 : 0)
        .scaleEffect(
            x: state.isPresented || reduceMotion ? 1 : 0.72,
            y: state.isPresented || reduceMotion ? 1 : 0.90,
            anchor: anchor
        )
        .offset(x: state.isPresented || reduceMotion ? 0 : slideOffset)
        .animation(
            reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.74),
            value: state.isPresented
        )
        .onChange(of: state.splashToken) { _, _ in
            fireSplash()
        }
        .onAppear {
            fireSplash()
        }
        .environment(\.colorScheme, .dark)
    }

    private func fireSplash() {
        guard !reduceMotion else {
            splashActive = false
            return
        }
        splashProgress = 0
        splashActive = true
        withAnimation(.easeOut(duration: 0.28)) {
            splashProgress = 1.0
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            if splashProgress >= 0.99 {
                splashActive = false
            }
        }
    }
}

private struct JunctionSplashArc: View {
    let progress: CGFloat
    let onRightEdge: Bool

    var body: some View {
        Canvas { context, size in
            let edgeX: CGFloat = onRightEdge ? size.width - 1 : 1
            let midY = size.height * 0.35
            let maxReach = min(size.height * 0.48, 34) * (0.35 + 0.65 * progress)
            let fade = Double(max(0, 1.0 - progress))

            var arc = Path()
            arc.move(to: CGPoint(x: edgeX, y: max(8, midY - maxReach)))
            arc.addQuadCurve(
                to: CGPoint(x: edgeX, y: min(size.height - 8, midY + maxReach)),
                control: CGPoint(x: onRightEdge ? edgeX - 10 * (1 - progress * 0.5) : edgeX + 10 * (1 - progress * 0.5), y: midY)
            )

            let gradient = Gradient(stops: [
                .init(color: Color(red: 0.0, green: 0.94, blue: 1.0), location: 0.0),
                .init(color: Color(red: 0.55, green: 0.36, blue: 0.96), location: 0.5),
                .init(color: Color(red: 1.0, green: 0.18, blue: 0.58), location: 1.0)
            ])
            let start = CGPoint(x: edgeX, y: max(8, midY - maxReach))
            let end = CGPoint(x: edgeX, y: min(size.height - 8, midY + maxReach))

            context.stroke(
                arc,
                with: .linearGradient(gradient, startPoint: start, endPoint: end),
                style: StrokeStyle(lineWidth: 6.0, lineCap: .round)
            )
            context.stroke(
                arc,
                with: .color(Color.cyan.opacity(0.45 * fade)),
                style: StrokeStyle(lineWidth: 3.2, lineCap: .round)
            )
            context.stroke(
                arc,
                with: .color(Color.white.opacity(0.95 * fade)),
                style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
            )
        }
        .opacity(Double(max(0, 1.0 - progress * 0.92)))
    }
}

private struct SideDockAppIconButton: View {
    let app: PinnedApp
    let onLaunch: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        Button(action: onLaunch) {
            ZStack {
                if isHovered {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.cyan.opacity(0.18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.cyan.opacity(0.55), lineWidth: 0.9)
                        )
                        .frame(width: 38, height: 38)
                }
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .frame(width: 38, height: 38)
            .scaleEffect(isHovered && !reduceMotion ? 1.18 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.68), value: isHovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(app.name)
        .accessibilityLabel("Open \(app.name)")
    }
}

private struct SideDockAddButton: View {
    let onTap: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let fgColor: Color = isHovered ? Color.cyan : Color.white.opacity(0.75)
        let bgColor: Color = isHovered ? Color.cyan.opacity(0.22) : Color.white.opacity(0.10)
        let strokeColor: Color = isHovered ? Color.cyan.opacity(0.65) : Color.white.opacity(0.16)
        let scale: CGFloat = (isHovered && !reduceMotion) ? 1.12 : 1.0
        let anim: Animation? = reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72)

        Button(action: onTap) {
            ZStack {
                Circle().fill(bgColor)
                Circle().strokeBorder(strokeColor, lineWidth: 0.8)
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(fgColor)
            }
            .frame(width: 28, height: 28)
            .scaleEffect(scale)
            .animation(anim, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("Add or manage pinned apps in Settings")
        .accessibilityLabel("Manage pinned apps")
    }
}
