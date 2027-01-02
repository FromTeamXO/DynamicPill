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
    var onScrollDelta: ((CGFloat) -> Void)?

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

    override func scrollWheel(with event: NSEvent) {
        guard event.phase != .cancelled else { return }
        let rawDelta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 14
        guard rawDelta.isFinite, rawDelta != 0 else { return }
        // In flipped reading order (offset 0 = top), scrolling down yields negative deltaY,
        // so subtracting advances the script upward across the eye-line marker.
        onScrollDelta?(-rawDelta)
    }

    override func cancelOperation(_ sender: Any?) {
        onKeyCommand?(.close)
    }
}

/// Manages the non-activating, screen-share-stealth borderless teleprompter window below the notch
/// or menu bar pill. Ordered above `.popUpMenu` so it never opens behind the Pill popover or Notch
/// island, and immediately orders out when hidden so steady-state CPU usage drops to 0%.
@MainActor
final class TeleprompterOverlayController {
    nonisolated(unsafe) private var panel: TeleprompterPanel?
    private var hostingView: NSHostingView<TeleprompterOverlayView>?
    private weak var boundController: TeleprompterController?
    private let liveScrollState = TeleprompterLiveScrollState()
    private var cancellables: Set<AnyCancellable> = []
    private var lastScreen: NSScreen?
    private var lastCapsuleRect: CGRect?
    private var customOriginOffset: CGSize?
    private var dragStartMouse: CGPoint?
    private var dragStartOrigin: CGPoint?
    private var dragStartAnchorOrigin: CGPoint?

    init() {}

    deinit {
        let existing = panel
        panel = nil
        guard let existing else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                existing.onKeyCommand = nil
                existing.onScrollDelta = nil
                existing.orderOut(nil)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    existing.onKeyCommand = nil
                    existing.onScrollDelta = nil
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
        dragStartMouse = nil
        dragStartOrigin = nil
        dragStartAnchorOrigin = nil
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

    private func anchorOrigin(
        size: CGSize,
        on screen: NSScreen,
        capsuleRect: CGRect
    ) -> CGPoint {
        let minX = screen.visibleFrame.minX + 8
        let maxX = max(minX, screen.visibleFrame.maxX - size.width - 8)
        let x = min(max((capsuleRect.midX - size.width / 2).rounded(), minX), maxX)
        let rawY = (capsuleRect.minY - 8 - size.height).rounded()
        let minY = screen.visibleFrame.minY + 8
        let maxY = max(minY, screen.visibleFrame.maxY - size.height - 8)
        let y = min(max(rawY, minY), maxY)
        return CGPoint(x: x, y: y)
    }

    private func clampedOrigin(
        _ origin: CGPoint,
        size: CGSize,
        on screen: NSScreen
    ) -> CGPoint {
        let minX = screen.visibleFrame.minX + 8
        let maxX = max(minX, screen.visibleFrame.maxX - size.width - 8)
        let minY = screen.visibleFrame.minY + 8
        let maxY = max(minY, screen.visibleFrame.maxY - size.height - 8)
        return CGPoint(
            x: min(max(origin.x.rounded(), minX), maxX),
            y: min(max(origin.y.rounded(), minY), maxY)
        )
    }

    private func resolvedFrame(
        for controller: TeleprompterController,
        on screen: NSScreen,
        capsuleRect: CGRect
    ) -> CGRect {
        let size = CGSize(
            width: CGFloat(TeleprompterController.clampedWidth(controller.panelWidth)).rounded(),
            height: CGFloat(TeleprompterController.clampedHeight(controller.panelHeight)).rounded()
        )
        let base = anchorOrigin(size: size, on: screen, capsuleRect: capsuleRect)
        let shifted: CGPoint
        if let offset = customOriginOffset {
            shifted = CGPoint(x: base.x + offset.width, y: base.y + offset.height)
        } else {
            shifted = base
        }
        return CGRect(origin: clampedOrigin(shifted, size: size, on: screen), size: size)
    }

    private func beginDrag() {
        guard let panel, let screen = lastScreen, let capsuleRect = lastCapsuleRect else { return }
        dragStartMouse = NSEvent.mouseLocation
        dragStartOrigin = panel.frame.origin
        dragStartAnchorOrigin = anchorOrigin(size: panel.frame.size, on: screen, capsuleRect: capsuleRect)
    }

    private func updateDrag() {
        guard let panel,
              let startMouse = dragStartMouse,
              let startOrigin = dragStartOrigin,
              let startAnchor = dragStartAnchorOrigin else { return }
        let currentMouse = NSEvent.mouseLocation
        let desired = CGPoint(
            x: startOrigin.x + (currentMouse.x - startMouse.x),
            y: startOrigin.y + (currentMouse.y - startMouse.y)
        )
        let screen = NSScreen.screens.first { $0.frame.contains(currentMouse) } ?? lastScreen
        let targetOrigin = screen.map { clampedOrigin(desired, size: panel.frame.size, on: $0) } ?? desired
        if let screen {
            lastScreen = screen
        }
        customOriginOffset = CGSize(
            width: targetOrigin.x - startAnchor.x,
            height: targetOrigin.y - startAnchor.y
        )
        if panel.frame.origin != targetOrigin {
            panel.setFrameOrigin(targetOrigin)
        }
    }

    private func endDrag() {
        dragStartMouse = nil
        dragStartOrigin = nil
        dragStartAnchorOrigin = nil
    }

    private func resetWindowPosition() {
        customOriginOffset = nil
        endDrag()
        guard let controller = boundController,
              let panel,
              let screen = lastScreen,
              let capsuleRect = lastCapsuleRect else { return }
        let frame = resolvedFrame(for: controller, on: screen, capsuleRect: capsuleRect)
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(frame, display: true, animate: animate)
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
            created.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
            created.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            panel = created
            targetPanel = created
        }

        targetPanel.onKeyCommand = { [weak self, weak controller] command in
            guard let self, let controller else { return }
            let maxOffset = self.liveScrollState.maxOffset > 0 ? self.liveScrollState.maxOffset : nil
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
                controller.nudge(lines: -1.5, maxOffset: maxOffset)
            case .nudgeDown:
                if controller.isScrolling {
                    controller.setScrollOffset(self.liveScrollState.offset)
                }
                controller.nudge(lines: 1.5, maxOffset: maxOffset)
            case .close:
                if controller.isScrolling {
                    controller.setScrollOffset(self.liveScrollState.offset)
                }
                controller.hide()
                self.hide()
            }
        }

        targetPanel.onScrollDelta = { [weak self, weak controller] delta in
            guard let self, let controller else { return }
            let maxOffset = self.liveScrollState.maxOffset
            if controller.isScrolling {
                var target = max(0, self.liveScrollState.offset + delta)
                if maxOffset > 0 { target = min(maxOffset, target) }
                controller.setScrollOffset(target)
                self.liveScrollState.offset = target
            } else {
                controller.adjustScrollOffset(by: delta, maxOffset: maxOffset > 0 ? maxOffset : nil)
                self.liveScrollState.offset = controller.scrollOffset
            }
        }

        if hostingView == nil {
            let host = NSHostingView(
                rootView: TeleprompterOverlayView(
                    controller: controller,
                    liveScrollState: liveScrollState,
                    onDragBegin: { [weak self] in self?.beginDrag() },
                    onDragChanged: { [weak self] in self?.updateDrag() },
                    onDragEnd: { [weak self] in self?.endDrag() },
                    onResetPosition: { [weak self] in self?.resetWindowPosition() }
                )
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
    var maxOffset: CGFloat = 0
}

private struct TeleprompterTextHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// AppKit drag handle that moves the borderless panel directly via `NSEvent.mouseLocation`
/// without SwiftUI coordinate feedback jitter. Double-clicking snaps back below the notch/pill.
private struct TeleprompterDragHandle: NSViewRepresentable {
    let onDragBegin: () -> Void
    let onDragChanged: () -> Void
    let onDragEnd: () -> Void
    let onResetPosition: () -> Void

    func makeNSView(context: Context) -> DragHandleNSView {
        let view = DragHandleNSView()
        view.toolTip = "Drag to move · Double-click to reset position"
        view.onDragBegin = onDragBegin
        view.onDragChanged = onDragChanged
        view.onDragEnd = onDragEnd
        view.onResetPosition = onResetPosition
        return view
    }

    func updateNSView(_ nsView: DragHandleNSView, context: Context) {
        nsView.onDragBegin = onDragBegin
        nsView.onDragChanged = onDragChanged
        nsView.onDragEnd = onDragEnd
        nsView.onResetPosition = onResetPosition
    }

    final class DragHandleNSView: NSView {
        var onDragBegin: (() -> Void)?
        var onDragChanged: (() -> Void)?
        var onDragEnd: (() -> Void)?
        var onResetPosition: (() -> Void)?
        private var isDragging = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: isDragging ? .closedHand : .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onResetPosition?()
                return
            }
            isDragging = true
            window?.invalidateCursorRects(for: self)
            NSCursor.closedHand.push()
            onDragBegin?()
        }

        override func mouseDragged(with event: NSEvent) {
            guard isDragging else { return }
            onDragChanged?()
        }

        override func mouseUp(with event: NSEvent) {
            guard isDragging else { return }
            isDragging = false
            NSCursor.pop()
            window?.invalidateCursorRects(for: self)
            onDragEnd?()
        }
    }
}

private struct TeleprompterOverlayView: View {
    @ObservedObject var controller: TeleprompterController
    let liveScrollState: TeleprompterLiveScrollState
    let onDragBegin: () -> Void
    let onDragChanged: () -> Void
    let onDragEnd: () -> Void
    let onResetPosition: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isHovered = false
    @State private var isCloseHovered = false
    @State private var measuredTextHeight: CGFloat = 0
    @State private var anchorDate: Date = Date()
    @State private var anchorOffset: CGFloat = 0
    @State private var isApplyingInternalCommit = false

    private var activeScroll: Bool {
        controller.isVisible && controller.isScrolling
    }

    private var controlsVisible: Bool {
        isHovered || !controller.isScrolling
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
                let topPad = max(20, eyeLineY - CGFloat(TeleprompterController.clampedFontSize(controller.fontSize) * 0.72))
                let bottomPad = viewportHeight * 0.58
                let maxOffset = maxScrollOffset
                let liveOffset = currentDisplayOffset(at: context.date, maxOffset: maxOffset)
                let progress: CGFloat = maxOffset > 0 ? min(1, max(0, liveOffset / maxOffset)) : 0
                let spacious = geo.size.width >= 390
                let _ = {
                    liveScrollState.offset = liveOffset
                    liveScrollState.maxOffset = maxOffset
                }()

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
                                .padding(.top, max(16, topPad))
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

                    // Soft multi-stop top & bottom fade scrims (no `.mask`).
                    VStack(spacing: 0) {
                        LinearGradient(
                            stops: [
                                .init(color: PremiumPalette.obsidianTop.opacity(0.98), location: 0.0),
                                .init(color: PremiumPalette.obsidianTop.opacity(0.76), location: 0.34),
                                .init(color: PremiumPalette.obsidianTop.opacity(0.28), location: 0.72),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(34, viewportHeight * 0.24))

                        Spacer(minLength: 0)

                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: PremiumPalette.obsidianBottom.opacity(0.32), location: 0.32),
                                .init(color: PremiumPalette.obsidianBottom.opacity(0.80), location: 0.68),
                                .init(color: PremiumPalette.obsidianBottom.opacity(0.98), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: min(controlsVisible ? 52 : 38, viewportHeight * 0.38))
                    }
                    .allowsHitTesting(false)

                    // Subtle center-left/right eye-line guide ticks.
                    eyeLineMarker(at: eyeLineY, width: geo.size.width)
                        .allowsHitTesting(false)

                    // Whisper-subtle reading progress hairline along bottom edge.
                    if maxOffset > 0 {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            HStack(spacing: 0) {
                                Rectangle()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                calmTint.opacity(0.18),
                                                calmTint.opacity(0.42)
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(0, (geo.size.width - 44) * progress), height: 1.5)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 22)
                            .padding(.bottom, 1)
                        }
                        .allowsHitTesting(false)
                    }

                    // Top drag bar + whisper title + always-reachable quiet close button.
                    VStack(spacing: 0) {
                        topBar(spacious: spacious)

                        Spacer(minLength: 0)

                        if controlsVisible {
                            controlBar(spacious: spacious)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 7)
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom))
                                )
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
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controller.isScrolling)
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

    private func topBar(spacious: Bool) -> some View {
        HStack(spacing: 6) {
            ZStack {
                TeleprompterDragHandle(
                    onDragBegin: onDragBegin,
                    onDragChanged: onDragChanged,
                    onDragEnd: onDragEnd,
                    onResetPosition: onResetPosition
                )

                HStack(spacing: 6) {
                    if isHovered, let title = controller.selectedScript?.title {
                        Text(title)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .tracking(0.3)
                            .foregroundStyle(PremiumPalette.inkTertiary)
                            .lineLimit(1)
                            .transition(.opacity)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 14)
                .allowsHitTesting(false)

                // Centered quiet drag grip capsule.
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.34 : 0.16))
                    .frame(width: 34, height: 3.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                if isHovered && spacious {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Text("Space · Scroll · Esc")
                            .font(.system(size: 8.5, weight: .medium, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary.opacity(0.85))
                            .transition(.opacity)
                    }
                    .padding(.trailing, 4)
                    .allowsHitTesting(false)
                }
            }
            .frame(height: 26)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Drag teleprompter to reposition. Double-click to snap back.")

            Button {
                controller.hide()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(isCloseHovered ? PremiumPalette.rose : PremiumPalette.inkPrimary.opacity(isHovered || !controller.isScrolling ? 0.78 : 0.42))
                    .frame(width: 20, height: 20)
                    .background(
                        Circle()
                            .fill(isCloseHovered ? PremiumPalette.rose.opacity(0.18) : Color.white.opacity(isHovered ? 0.08 : 0.04))
                    )
                    .overlay(
                        Circle()
                            .strokeBorder(isCloseHovered ? PremiumPalette.rose.opacity(0.38) : PremiumPalette.cardStroke.opacity(isHovered ? 1.0 : 0.55), lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isCloseHovered = $0 }
            .padding(.trailing, 10)
            .help("Hide Teleprompter (Esc)")
            .accessibilityLabel("Hide Teleprompter")
        }
        .padding(.top, 2)
    }

    private func eyeLineMarker(at y: CGFloat, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: max(0, y - 0.5))
            HStack(spacing: 0) {
                Capsule()
                    .fill(PremiumPalette.champagne.opacity(0.76))
                    .frame(width: 9, height: 2)
                    .padding(.leading, 8)
                Rectangle()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: PremiumPalette.champagne.opacity(0.22), location: 0.0),
                                .init(color: Color.white.opacity(0.055), location: 0.2),
                                .init(color: Color.white.opacity(0.055), location: 0.8),
                                .init(color: PremiumPalette.champagne.opacity(0.22), location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(0, width - 34), height: 0.5)
                Capsule()
                    .fill(PremiumPalette.champagne.opacity(0.76))
                    .frame(width: 9, height: 2)
                    .padding(.trailing, 8)
            }
            Spacer(minLength: 0)
        }
    }

    private func controlBar(spacious: Bool) -> some View {
        let btnSize: CGFloat = spacious ? 21 : 19
        let stepSpacing: CGFloat = spacious ? 3 : 2
        let groupSpacing: CGFloat = spacious ? 5 : 3

        return HStack(spacing: groupSpacing) {
            Button {
                controller.toggleScroll()
            } label: {
                Image(systemName: controller.isScrolling ? "pause.fill" : "play.fill")
                    .font(.system(size: spacious ? 9.5 : 9, weight: .bold))
                    .foregroundStyle(controller.isScrolling ? PremiumPalette.pearl : PremiumPalette.obsidianBottom)
                    .frame(width: btnSize + 2, height: btnSize + 1)
                    .background(
                        Circle().fill(controller.isScrolling ? PremiumPalette.cardElevated : PremiumPalette.pearl)
                    )
                    .overlay(
                        Circle().strokeBorder(controller.isScrolling ? Color.white.opacity(0.22) : Color.clear, lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            .help(controller.isScrolling ? "Pause Auto-Scroll (Space)" : "Play Auto-Scroll (Space)")
            .accessibilityLabel(controller.isScrolling ? "Pause Teleprompter" : "Play Teleprompter")

            miniButton(
                symbol: "arrow.counterclockwise",
                tint: PremiumPalette.inkSecondary,
                size: btnSize,
                label: "Restart Teleprompter from Top",
                help: "Restart to Top"
            ) {
                anchorOffset = 0
                anchorDate = Date()
                liveScrollState.offset = 0
                controller.resetPosition()
            }

            Divider()
                .frame(height: 11)
                .overlay(PremiumPalette.cardStroke)

            // Speed controls (WPM)
            HStack(spacing: stepSpacing) {
                miniButton(
                    symbol: "minus",
                    tint: PremiumPalette.inkSecondary,
                    size: btnSize - 1,
                    label: "Decrease Scroll Speed",
                    help: "Slower (−15 WPM)"
                ) {
                    controller.adjustSpeed(by: -15)
                }

                Text(spacious ? "\(Int(controller.speedWPM.rounded())) wpm" : "\(Int(controller.speedWPM.rounded()))")
                    .font(.system(size: spacious ? 9.5 : 9, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(minWidth: spacious ? 44 : 22)
                    .lineLimit(1)
                    .accessibilityLabel("Scroll speed \(Int(controller.speedWPM.rounded())) words per minute")

                miniButton(
                    symbol: "plus",
                    tint: PremiumPalette.inkSecondary,
                    size: btnSize - 1,
                    label: "Increase Scroll Speed",
                    help: "Faster (+15 WPM)"
                ) {
                    controller.adjustSpeed(by: 15)
                }
            }

            Divider()
                .frame(height: 11)
                .overlay(PremiumPalette.cardStroke)

            // Font size controls (pt)
            HStack(spacing: stepSpacing) {
                miniButton(
                    symbol: "textformat.size.smaller",
                    tint: PremiumPalette.inkSecondary,
                    size: btnSize - 1,
                    label: "Decrease Font Size",
                    help: "Smaller Text (−1pt)"
                ) {
                    controller.adjustFontSize(by: -1)
                }

                Text(spacious ? "\(Int(controller.fontSize.rounded()))pt" : "\(Int(controller.fontSize.rounded()))")
                    .font(.system(size: spacious ? 9.5 : 9, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(minWidth: spacious ? 26 : 16)
                    .lineLimit(1)
                    .accessibilityLabel("Font size \(Int(controller.fontSize.rounded())) points")

                miniButton(
                    symbol: "textformat.size.larger",
                    tint: PremiumPalette.inkSecondary,
                    size: btnSize - 1,
                    label: "Increase Font Size",
                    help: "Larger Text (+1pt)"
                ) {
                    controller.adjustFontSize(by: 1)
                }
            }

            Divider()
                .frame(height: 11)
                .overlay(PremiumPalette.cardStroke)

            miniButton(
                symbol: controller.stealthFromScreenShare ? "eye.slash.fill" : "eye",
                tint: controller.stealthFromScreenShare ? PremiumPalette.sage : PremiumPalette.amber,
                size: btnSize,
                label: controller.stealthFromScreenShare ? "Hidden from Screen Share" : "Visible in Screen Share",
                help: controller.stealthFromScreenShare ? "Stealth On (Hidden from Screen Share)" : "Stealth Off (Visible in Screen Share)"
            ) {
                controller.stealthFromScreenShare.toggle()
            }

            Button {
                controller.hide()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                    if spacious {
                        Text("Hide")
                            .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(PremiumPalette.rose)
                .padding(.horizontal, spacious ? 7 : 0)
                .frame(minWidth: btnSize + 1, minHeight: btnSize)
                .background(
                    Capsule(style: .continuous)
                        .fill(PremiumPalette.rose.opacity(0.14))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(PremiumPalette.rose.opacity(0.30), lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .help("Hide Teleprompter (Esc)")
            .accessibilityLabel("Hide Teleprompter")
        }
        .padding(.horizontal, spacious ? 8 : 6)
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
        size: CGFloat,
        label: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size >= 20 ? 9.5 : 8.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(PremiumPalette.cardRecessed)
                )
                .overlay(
                    Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(label)
    }
}
