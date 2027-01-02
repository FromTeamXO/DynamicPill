import AppKit
import Combine
import SwiftUI

private enum TeleprompterKeyCommand {
    case toggleScroll
    case nudgeUp
    case nudgeDown
    case close
}

private final class TeleprompterPanel: NSPanel {
    var onKeyCommand: ((TeleprompterKeyCommand) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: // Space
            onKeyCommand?(.toggleScroll)
        case 126: // Up arrow
            onKeyCommand?(.nudgeUp)
        case 125: // Down arrow
            onKeyCommand?(.nudgeDown)
        case 53: // Escape
            onKeyCommand?(.close)
        default:
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onKeyCommand?(.close)
    }
}

/// Manages the non-activating, screen-share-stealth borderless teleprompter window below the notch.
/// Immediately orders out when hidden so steady-state CPU usage drops to 0%.
@MainActor
final class TeleprompterOverlayController {
    nonisolated(unsafe) private var panel: TeleprompterPanel?
    private var hostingView: NSHostingView<TeleprompterOverlayView>?
    private weak var boundController: TeleprompterController?
    private let liveScrollState = TeleprompterLiveScrollState()
    private var cancellables: Set<AnyCancellable> = []
    private var lastScreen: NSScreen?
    private var lastCapsuleRect: CGRect?

    init() {}

    deinit {
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                existing.onKeyCommand = nil
                existing.orderOut(nil)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    existing.onKeyCommand = nil
                    existing.orderOut(nil)
                }
            }
        }
    }

    func update(controller: TeleprompterController, on screen: NSScreen, capsuleRect: CGRect) {
        lastScreen = screen
        lastCapsuleRect = capsuleRect
        bindIfNeeded(controller: controller)

        guard controller.isVisible else {
            hide()
            return
        }

        let frame = resolvedFrame(for: controller, on: screen, capsuleRect: capsuleRect)
        let targetPanel = ensurePanel(for: controller, frame: frame)
        targetPanel.sharingType = controller.stealthFromScreenShare ? .none : .readOnly
        if targetPanel.frame != frame {
            targetPanel.setFrame(frame, display: true)
        }
        if !targetPanel.isVisible {
            targetPanel.orderFrontRegardless()
        }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    private func bindIfNeeded(controller: TeleprompterController) {
        guard boundController !== controller else { return }
        cancellables.removeAll()
        boundController = controller
        hostingView = nil
        if let existing = panel {
            existing.contentView = nil
        }

        controller.$isVisible
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak controller] visible in
                guard let self, let controller else { return }
                if visible {
                    if let screen = self.lastScreen, let rect = self.lastCapsuleRect {
                        self.update(controller: controller, on: screen, capsuleRect: rect)
                    }
                } else {
                    self.hide()
                }
            }
            .store(in: &cancellables)

        controller.$stealthFromScreenShare
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] stealth in
                self?.panel?.sharingType = stealth ? .none : .readOnly
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(
            controller.$panelWidth.removeDuplicates(),
            controller.$panelHeight.removeDuplicates()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self, weak controller] _, _ in
            guard let self, let controller, controller.isVisible,
                  let screen = self.lastScreen, let rect = self.lastCapsuleRect,
                  let panel = self.panel else { return }
            let frame = self.resolvedFrame(for: controller, on: screen, capsuleRect: rect)
            if panel.frame != frame {
                panel.setFrame(frame, display: true)
            }
        }
        .store(in: &cancellables)
    }

    private func resolvedFrame(
        for controller: TeleprompterController,
        on screen: NSScreen,
        capsuleRect: CGRect
    ) -> CGRect {
        let width = CGFloat(TeleprompterController.clampedWidth(controller.panelWidth)).rounded()
        let height = CGFloat(TeleprompterController.clampedHeight(controller.panelHeight)).rounded()
        let minX = screen.frame.minX + 8
        let maxX = max(minX, screen.frame.maxX - width - 8)
        let x = min(max((capsuleRect.midX - width / 2).rounded(), minX), maxX)
        let rawY = (capsuleRect.minY - 8 - height).rounded()
        let minY = screen.visibleFrame.minY + 8
        let maxY = max(minY, screen.frame.maxY - height - 8)
        let y = min(max(rawY, minY), maxY)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func ensurePanel(for controller: TeleprompterController, frame: CGRect) -> TeleprompterPanel {
        let targetPanel: TeleprompterPanel
        if let existing = panel {
            targetPanel = existing
        } else {
            let created = TeleprompterPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = false
            created.ignoresMouseEvents = false
            created.isMovable = false
            created.isMovableByWindowBackground = false
            created.hidesOnDeactivate = false
            created.isReleasedWhenClosed = false
            created.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 4)
            created.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            panel = created
            targetPanel = created
        }

        targetPanel.onKeyCommand = { [weak self, weak controller] command in
            guard let self, let controller else { return }
            switch command {
            case .toggleScroll:
                if controller.isScrolling {
                    controller.setScrollOffset(self.liveScrollState.offset)
                }
                controller.toggleScroll()
            case .nudgeUp:
                if controller.isScrolling {
                    controller.setScrollOffset(self.liveScrollState.offset)
                }
                controller.nudge(lines: -1.5)
            case .nudgeDown:
                if controller.isScrolling {
                    controller.setScrollOffset(self.liveScrollState.offset)
                }
                controller.nudge(lines: 1.5)
            case .close:
                if controller.isScrolling {
                    controller.setScrollOffset(self.liveScrollState.offset)
                }
                controller.hide()
                self.hide()
            }
        }

        if hostingView == nil {
            let host = NSHostingView(
                rootView: TeleprompterOverlayView(controller: controller, liveScrollState: liveScrollState)
            )
            host.sizingOptions = []
            host.wantsLayer = true
            host.frame = CGRect(origin: .zero, size: frame.size)
            host.autoresizingMask = [.width, .height]
            targetPanel.contentView = host
            hostingView = host
        }
        return targetPanel
    }
}

@MainActor
private final class TeleprompterLiveScrollState {
    var offset: CGFloat = 0
}

private struct TeleprompterTextHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct TeleprompterOverlayView: View {
    @ObservedObject var controller: TeleprompterController
    let liveScrollState: TeleprompterLiveScrollState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isHovered = false
    @State private var measuredTextHeight: CGFloat = 0
    @State private var anchorDate: Date = Date()
    @State private var anchorOffset: CGFloat = 0
    @State private var isApplyingInternalCommit = false

    private var activeScroll: Bool {
        controller.isVisible && controller.isScrolling
    }

    private var maxScrollOffset: CGFloat {
        max(0, measuredTextHeight - CGFloat(TeleprompterController.clampedFontSize(controller.fontSize) * 1.2))
    }

    var body: some View {
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let cornerRadius: CGFloat = 22
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let chromeOpacity = TeleprompterController.clampedOpacity(controller.opacity)
        let calmTint: Color = controller.stealthFromScreenShare ? PremiumPalette.sage : PremiumPalette.pearl

        TimelineView(.animation(minimumInterval: lowPower ? 1.0 / 30.0 : 1.0 / 60.0, paused: !activeScroll)) { context in
            GeometryReader { geo in
                let viewportHeight = max(60, geo.size.height)
                let eyeLineY = (viewportHeight * 0.36).rounded()
                let topPad = eyeLineY - CGFloat(TeleprompterController.clampedFontSize(controller.fontSize) * 0.72)
                let bottomPad = viewportHeight * 0.58
                let maxOffset = maxScrollOffset
                let liveOffset = currentDisplayOffset(at: context.date, maxOffset: maxOffset)
                let _ = (liveScrollState.offset = liveOffset)

                ZStack {
                    ObsidianTitaniumSurface(
                        tint: calmTint,
                        tintStrength: 0.08,
                        cornerRadius: cornerRadius,
                        lineWidth: 0.65,
                        isHovered: isHovered
                    )

                    // Scrolling script canvas clipped cleanly with gradient edge fades (zero `.mask`).
                    ZStack(alignment: .top) {
                        if let script = controller.selectedScript {
                            Text(script.body)
                                .font(.system(size: TeleprompterController.clampedFontSize(controller.fontSize), weight: .medium, design: .default))
                                .lineSpacing(CGFloat(TeleprompterController.clampedFontSize(controller.fontSize) * 0.32))
                                .foregroundStyle(PremiumPalette.inkPrimary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    GeometryReader { textGeo in
                                        Color.clear.preference(key: TeleprompterTextHeightKey.self, value: textGeo.size.height)
                                    }
                                )
                                .padding(.horizontal, 26)
                                .padding(.top, max(8, topPad))
                                .padding(.bottom, bottomPad)
                                .offset(y: -liveOffset)
                        } else {
                            Text("No script selected")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(PremiumPalette.inkTertiary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .clipped()

                    // Soft top & bottom fade scrims (no `.mask`).
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [
                                PremiumPalette.obsidianTop.opacity(0.96),
                                PremiumPalette.obsidianTop.opacity(0.48),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(34, viewportHeight * 0.24))

                        Spacer(minLength: 0)

                        LinearGradient(
                            colors: [
                                .clear,
                                PremiumPalette.obsidianBottom.opacity(0.55),
                                PremiumPalette.obsidianBottom.opacity(0.96)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(38, viewportHeight * 0.28))
                    }
                    .allowsHitTesting(false)

                    // Subtle center-left/right eye-line guide ticks.
                    eyeLineMarker(at: eyeLineY, width: geo.size.width)
                        .allowsHitTesting(false)

                    // Subtle script title whisper + bottom hover control bar.
                    VStack(spacing: 0) {
                        if isHovered, let title = controller.selectedScript?.title {
                            HStack(spacing: 6) {
                                Text(title)
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .tracking(0.35)
                                    .foregroundStyle(PremiumPalette.inkTertiary)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Text("Space · ↑↓ · Esc")
                                    .font(.system(size: 9, weight: .medium, design: .rounded))
                                    .foregroundStyle(PremiumPalette.inkTertiary.opacity(0.85))
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .transition(.opacity)
                        }

                        Spacer(minLength: 0)

                        if isHovered {
                            hoverControls
                                .padding(.bottom, 8)
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                        }
                    }
                }
                .clipShape(shape)
                .contentShape(shape)
                .opacity(chromeOpacity)
                .onPreferenceChange(TeleprompterTextHeightKey.self) { height in
                    measuredTextHeight = height
                }
                .onChange(of: liveOffset >= maxOffset && maxOffset > 0 && activeScroll) { _, reachedEnd in
                    guard reachedEnd else { return }
                    DispatchQueue.main.async {
                        guard controller.isScrolling else { return }
                        isApplyingInternalCommit = true
                        controller.pauseAtEnd(maxOffset: maxOffset)
                        anchorOffset = controller.scrollOffset
                        anchorDate = Date()
                        isApplyingInternalCommit = false
                    }
                }
            }
        }
        .onAppear {
            anchorOffset = controller.scrollOffset
            anchorDate = Date()
        }
        .onChange(of: controller.isScrolling) { wasScrolling, scrolling in
            if scrolling {
                anchorOffset = controller.scrollOffset
                anchorDate = Date()
            } else if wasScrolling && !isApplyingInternalCommit {
                let committed = computedAdvancedOffset(at: Date(), maxOffset: maxScrollOffset)
                anchorOffset = committed
                anchorDate = Date()
                liveScrollState.offset = committed
                isApplyingInternalCommit = true
                controller.setScrollOffset(committed)
                isApplyingInternalCommit = false
            }
        }
        .onChange(of: controller.speedWPM) { _, _ in
            guard activeScroll else { return }
            let now = Date()
            let snapped = computedAdvancedOffset(at: now, maxOffset: maxScrollOffset)
            anchorOffset = snapped
            anchorDate = now
            liveScrollState.offset = snapped
        }
        .onChange(of: controller.fontSize) { _, _ in
            guard activeScroll else { return }
            let now = Date()
            let snapped = computedAdvancedOffset(at: now, maxOffset: maxScrollOffset)
            anchorOffset = snapped
            anchorDate = now
            liveScrollState.offset = snapped
        }
        .onChange(of: controller.scrollOffset) { _, newValue in
            guard !isApplyingInternalCommit else { return }
            anchorOffset = newValue
            anchorDate = Date()
            liveScrollState.offset = newValue
        }
        .onHover { hovering in
            if reduceMotion {
                isHovered = hovering
            } else {
                withAnimation(.easeOut(duration: 0.16)) {
                    isHovered = hovering
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Teleprompter")
    }

    private func computedAdvancedOffset(at now: Date, maxOffset: CGFloat) -> CGFloat {
        let elapsed = max(0, now.timeIntervalSince(anchorDate))
        let advanced = TeleprompterController.advanceOffset(
            current: anchorOffset,
            elapsed: elapsed,
            speedWPM: controller.speedWPM,
            fontSize: controller.fontSize
        )
        return maxOffset > 0 ? min(maxOffset, advanced) : advanced
    }

    private func currentDisplayOffset(at now: Date, maxOffset: CGFloat) -> CGFloat {
        guard activeScroll else {
            return min(maxOffset > 0 ? maxOffset : controller.scrollOffset, max(0, controller.scrollOffset))
        }
        return computedAdvancedOffset(at: now, maxOffset: maxOffset)
    }

    private func eyeLineMarker(at y: CGFloat, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: max(0, y - 0.5))
            HStack(spacing: 0) {
                Capsule()
                    .fill(PremiumPalette.champagne.opacity(0.72))
                    .frame(width: 9, height: 2)
                    .padding(.leading, 8)
                Rectangle()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: PremiumPalette.champagne.opacity(0.18), location: 0.0),
                                .init(color: Color.white.opacity(0.05), location: 0.2),
                                .init(color: Color.white.opacity(0.05), location: 0.8),
                                .init(color: PremiumPalette.champagne.opacity(0.18), location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(0, width - 34), height: 0.5)
                Capsule()
                    .fill(PremiumPalette.champagne.opacity(0.72))
                    .frame(width: 9, height: 2)
                    .padding(.trailing, 8)
            }
            Spacer(minLength: 0)
        }
    }

    private var hoverControls: some View {
        HStack(spacing: 5) {
            miniButton(
                symbol: controller.isScrolling ? "pause.fill" : "play.fill",
                tint: controller.isScrolling ? PremiumPalette.pearl : PremiumPalette.inkPrimary,
                label: controller.isScrolling ? "Pause Teleprompter" : "Play Teleprompter"
            ) {
                controller.toggleScroll()
            }

            miniButton(
                symbol: "arrow.counterclockwise",
                tint: PremiumPalette.inkSecondary,
                label: "Reset Teleprompter Position"
            ) {
                anchorOffset = 0
                anchorDate = Date()
                liveScrollState.offset = 0
                controller.resetPosition()
            }

            Divider()
                .frame(height: 12)
                .overlay(PremiumPalette.cardStroke)

            miniButton(
                symbol: "minus",
                tint: PremiumPalette.inkSecondary,
                label: "Decrease Reading Speed"
            ) {
                controller.adjustSpeed(by: -15)
            }

            Text("\(Int(controller.speedWPM.rounded()))")
                .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(PremiumPalette.inkPrimary)
                .frame(minWidth: 26)
                .accessibilityLabel("Reading speed \(Int(controller.speedWPM.rounded())) words per minute")

            miniButton(
                symbol: "plus",
                tint: PremiumPalette.inkSecondary,
                label: "Increase Reading Speed"
            ) {
                controller.adjustSpeed(by: 15)
            }

            Divider()
                .frame(height: 12)
                .overlay(PremiumPalette.cardStroke)

            miniButton(
                symbol: controller.stealthFromScreenShare ? "eye.slash.fill" : "eye",
                tint: controller.stealthFromScreenShare ? PremiumPalette.sage : PremiumPalette.amber,
                label: controller.stealthFromScreenShare ? "Hidden from Screen Share" : "Visible in Screen Share"
            ) {
                controller.stealthFromScreenShare.toggle()
            }

            miniButton(
                symbol: "xmark",
                tint: PremiumPalette.inkSecondary,
                label: "Close Teleprompter"
            ) {
                controller.hide()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(PremiumPalette.obsidianBottom.opacity(0.92))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55)
        )
    }

    private func miniButton(
        symbol: String,
        tint: Color,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(PremiumPalette.cardRecessed)
                )
                .overlay(
                    Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
