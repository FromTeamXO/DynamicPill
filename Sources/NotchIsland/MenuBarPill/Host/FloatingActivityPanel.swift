import AppKit
import QuartzCore
import UniformTypeIdentifiers

// AppKit owns the menu bar location, hit region, and visibility of this single
// item. No screen-sized panel, notch coordinates, or notch overlays are needed.
final class PillImage: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // The resting pill only changes five small shapes. Reuse its rendered
    // background instead of rasterizing artwork and gradients on every beat.
    private var meters: [CALayer] = []
    var meterOrigin: CGFloat?
    func updateMeters(_ values: [CGFloat]) {
        guard meterOrigin != nil || !meters.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let origin = meterOrigin, let image else {
            for meter in meters { meter.isHidden = true }
            return
        }
        let width: CGFloat = 1.6
        if meters.isEmpty {
            wantsLayer = true
            meters = (0..<6).map { _ in
                let meter = CALayer()
                meter.backgroundColor = NSColor.white.withAlphaComponent(0.58).cgColor
                meter.zPosition = 1 // Above the backing image, including after AppKit relayout.
                meter.cornerRadius = width / 2
                layer?.addSublayer(meter)
                return meter
            }
        }
        for (index, meter) in meters.enumerated() {
            let height = WaveformView.compactHeight(index, bars: values)
            let x = bounds.maxX - image.size.width + origin + CGFloat(index) * width * 1.8
            meter.isHidden = false
            meter.frame = CGRect(x: x, y: bounds.midY - height / 2, width: width, height: height)
        }
    }
}


final class FileReceiver: NSView {
    var onFiles: (([URL]) -> Void)?
    var onHover: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Keep ordinary clicks and Command-dragging with NSStatusBarButton.
        if NSEvent.pressedMouseButtons == 0 || NSApp.currentEvent?.type == .leftMouseDown || NSApp.currentEvent?.type == .rightMouseDown || NSEvent.modifierFlags.contains(.command) {
            return nil
        }
        return super.hitTest(point)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) else { return [] }
        onHover?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onHover?(false) }
    override func draggingEnded(_ sender: NSDraggingInfo) { onHover?(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        defer { onHover?(false) }
        return receive(sender.draggingPasteboard)
    }

    func receive(_ board: NSPasteboard) -> Bool {
        let files = DropTrayManager.files(in: board)
        guard !files.isEmpty else { return false }
        onFiles?(files)
        return true
    }
}

final class ActivityPopoverPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingActivityPanel {
    private let panel: ActivityPopoverPanel
    private weak var anchorView: NSView?
    private var anchorCenter: CGFloat = 0
    private var topEdge: CGFloat = 0
    nonisolated(unsafe) private var globalMouseMonitor: Any?
    nonisolated(unsafe) private var localKeyMonitor: Any?
    nonisolated(unsafe) private var frameObserver: NSObjectProtocol?
    let reveal = PanelReveal()
    var requestFrames: (() -> Void)?

    var containsPointer: Bool {
        panel.isVisible && panel.frame.insetBy(dx: -5, dy: -10).contains(NSEvent.mouseLocation)
    }

    var frame: CGRect { panel.frame }

    var animates = true
    private(set) var isShown = false
    var onPaste: (() -> Void)?
    var onWillClose: (() -> Void)?
    var onDidClose: (() -> Void)?
    var shouldStayOpen: (() -> Bool)?

    func setPinned(_ pinned: Bool) {
        panel.level = pinned ? .floating : .popUpMenu
        panel.collectionBehavior = pinned
            ? [.moveToActiveSpace, .ignoresCycle]
            : [.transient, .moveToActiveSpace, .ignoresCycle]
    }

    var appearance: NSAppearance? {
        get { panel.appearance }
        set { panel.appearance = newValue }
    }

    var contentViewController: NSViewController? {
        get { panel.contentViewController }
        set {
            if let frameObserver {
                NotificationCenter.default.removeObserver(frameObserver)
                self.frameObserver = nil
            }
            let promoting = isShown && panel.contentViewController is PanelHost<MusicPreview>
                && newValue is PanelHost<ActivityPanel>
            let previousWidth = panel.frame.width
            panel.contentViewController = newValue
            guard let view = newValue?.view else { return }
            view.wantsLayer = true
            view.layer?.cornerRadius = newValue is PanelHost<MusicPreview> ? 0 : 28
            view.layer?.cornerCurve = .continuous
            view.layer?.masksToBounds = !(newValue is PanelHost<MusicPreview>)
            view.postsFrameChangedNotifications = true
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: view,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resizeKeepingTopEdge()
                }
            }
            if isShown { resizeKeepingTopEdge() }
            if promoting && animates && panel.frame.width > previousWidth {
                reveal.expand(fromWidth: previousWidth, toWidth: panel.frame.width)
                requestFrames?()
            }
        }
    }

    init() {
        panel = ActivityPopoverPanel(
            contentRect: NSRect(x: 0, y: 0, width: 358, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle]
        panel.isMovableByWindowBackground = false
    }

    deinit {
        if let globalMouseMonitor { NSEvent.removeMonitor(globalMouseMonitor) }
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let frameObserver { NotificationCenter.default.removeObserver(frameObserver) }
    }

    func show(relativeTo rect: NSRect, of view: NSView, preferredEdge: NSRectEdge) {
        guard let window = view.window else { return }
        anchorView = view
        // The item can grow leftward while the panel is open. Keep the
        // original anchor so timer updates never move controls under the mouse.
        anchorCenter = window.convertToScreen(view.convert(rect, to: nil)).midX
        topEdge = window.frame.minY - 4
        guard let targetFrame = targetFrame(for: view) else { return }

        isShown = true
        // The diagnostic harness drives its own clicks. Outside clicks in
        // unrelated apps must not dismiss the temporary panel mid-assertion.
        if !(CommandLine.arguments.contains("--check-activities") && CommandLine.arguments.contains("--check-popover")) {
            installMonitors()
        }

        panel.setFrame(targetFrame, display: false)
        reveal.align(center: anchorCenter, frame: targetFrame)
        reveal.begin(open: true, animated: animates)
        panel.ignoresMouseEvents = false
        panel.orderFrontRegardless()
        if reveal.running { requestFrames?() }
    }

    func bringForward() {
        guard isShown else { return }
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func performClose(_ sender: Any?) {
        guard isShown else { return }
        isShown = false
        panel.ignoresMouseEvents = true
        removeMonitors()
        onWillClose?()
        reveal.begin(open: false, animated: animates && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        if reveal.running { requestFrames?() } else { finishClosing() }
    }

    func advance(at now: Double, finish: Bool) {
        guard reveal.running else { return }
        reveal.advance(at: now, finish: finish)
        if !isShown && !reveal.running { finishClosing() }
    }

    private func finishClosing() {
        panel.orderOut(nil)
        onDidClose?()
    }

    func resizeKeepingTopEdge() {
        guard isShown, let anchorView, let nextFrame = targetFrame(for: anchorView) else { return }
        guard panel.frame != nextFrame else { return }
        reveal.align(center: anchorCenter, frame: nextFrame)
        // SwiftUI already animates content size. Animating the window as
        // well would feed every intermediate frame back into this observer
        // and start overlapping live-resize passes in NSHostingView.
        panel.setFrame(nextFrame, display: true)
    }

    private func targetFrame(for view: NSView) -> NSRect? {
        guard let anchorWindow = view.window else { return nil }
        let size = contentViewController?.view.fittingSize ?? CGSize(width: 358, height: 420)
        let fit = CGSize(width: ceil(size.width), height: ceil(size.height))
        guard fit.width > 0, fit.height > 0 else { return nil }
        let screenFrame = (anchorWindow.screen ?? NSScreen.main)?.visibleFrame ?? NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(round(anchorCenter - fit.width / 2), screenFrame.minX + 10), screenFrame.maxX - fit.width - 10)
        let y = round(topEdge - fit.height)
        return NSRect(x: x, y: y, width: fit.width, height: fit.height)
    }

    private func anchorContainsCursor() -> Bool {
        guard let anchorView, let anchorWindow = anchorView.window else { return false }
        return anchorWindow.frame.contains(NSEvent.mouseLocation)
    }

    private func installMonitors() {
        removeMonitors()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isShown else { return }
                let point = NSEvent.mouseLocation
                if self.shouldStayOpen?() == true { return }
                if !self.panel.frame.contains(point) && !self.anchorContainsCursor() {
                    self.performClose(nil)
                }
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated {
                if self?.panel.isKeyWindow == true,
                   event.modifierFlags.intersection([.command, .shift, .control, .option]) == .command,
                   event.charactersIgnoringModifiers?.lowercased() == "v" {
                    if !event.isARepeat { self?.onPaste?() }
                    return true
                }
                if event.keyCode == 53, let self, self.isShown {
                    self.performClose(nil)
                    return true
                }
                return false
            }
            return consumed ? nil : event
        }
    }

    private func removeMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
    }
}
