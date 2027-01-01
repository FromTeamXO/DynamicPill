import AppKit
import Combine
import CoreGraphics
import Foundation

/// Manages a pure-black top bar behind the macOS menu bar on notched displays
/// to visually blend the hardware cutout into a continuous black bezel.
@MainActor
public final class HideNotchOverlayController {
    nonisolated(unsafe) private var windows: [UInt32: NSPanel] = [:]
    private var observations = Set<AnyCancellable>()
    private var isEnabled = false
    private var isFullscreenHidden = false
    private var isSuspended = false

    public init() {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.sync()
            }
            .store(in: &observations)
    }

    deinit {
        let panels = Array(windows.values)
        windows.removeAll()
        guard !panels.isEmpty else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                for window in panels { window.orderOut(nil) }
            }
        } else {
            DispatchQueue.main.async {
                for window in panels { window.orderOut(nil) }
            }
        }
    }

    /// Pure geometry helper: returns `nil` for non-notched displays, or the exact
    /// full-width black top strip covering `safeAreaTop` flush with `frame.maxY`.
    public static func overlayFrame(for display: DisplayInfo) -> CGRect? {
        guard display.hasNotch, display.safeAreaTop > 0, display.frame.width > 0 else {
            return nil
        }
        return CGRect(
            x: display.frame.minX,
            y: display.frame.maxY - display.safeAreaTop,
            width: display.frame.width,
            height: display.safeAreaTop
        )
    }

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        sync()
    }

    public func setFullscreenHidden(_ hidden: Bool) {
        guard isFullscreenHidden != hidden else { return }
        isFullscreenHidden = hidden
        sync()
    }

    public func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        sync()
    }

    private func sync() {
        let shouldShow = isEnabled && !isFullscreenHidden && !isSuspended && !FullscreenDetector.isMenuBarHiddenForFullscreen()
        guard shouldShow else {
            hideAll()
            return
        }

        let displays = DisplayResolver.connectedDisplays()
        var activeIDs = Set<UInt32>()

        for display in displays {
            guard let frame = Self.overlayFrame(for: display) else { continue }
            activeIDs.insert(display.id)
            let panel = windows[display.id] ?? makePanel(frame: frame)
            windows[display.id] = panel
            if panel.frame != frame {
                panel.setFrame(frame, display: true)
            }
            panel.orderFrontRegardless()
        }

        let staleIDs = windows.keys.filter { !activeIDs.contains($0) }
        for id in staleIDs {
            windows[id]?.orderOut(nil)
            windows.removeValue(forKey: id)
        }
    }

    private func hideAll() {
        for window in windows.values {
            window.orderOut(nil)
        }
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = true
        panel.backgroundColor = .black
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Sit immediately behind the system menu bar text/icons so items and capsule stay readable.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        return panel
    }
}
