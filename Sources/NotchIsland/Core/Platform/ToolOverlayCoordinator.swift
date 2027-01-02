import AppKit
import Combine
import Foundation

/// Shared overlay and tool-service lifecycle coordinator owned by `NotchIslandApp`.
/// Keeps Teleprompter, Camera Mirror, Keystroke HUD, Window Drag-to-Snap, Terminal,
/// Cleaning Lock, System Pulse, Global Audio Output, and Local Developer API working
/// identically in **both** Notch Overlay mode and Menu Bar Pill mode while each host
/// keeps its own visual animations and transitions strictly separate.
@MainActor
final class ToolOverlayCoordinator {
    struct Anchor {
        let screen: NSScreen
        let rect: CGRect
    }

    private let model: ActivityModel
    private let powerLifecycle: SystemPowerLifecycle
    private let teleprompterOverlay = TeleprompterOverlayController()
    private let cameraMirrorOverlay = CameraMirrorOverlayController()
    private let keystrokeOverlay = KeystrokeHUDOverlayController()
    private let snapZoneOverlay = WindowSnapZoneOverlayController()
    private var cancellables = Set<AnyCancellable>()
    private var isStarted = false
    private var wasTeleprompterVisible = false
    private var wasCameraMirrorOpen = false

    /// Provided by `NotchIslandApp` so overlays anchor under the active host
    /// (Notch capsule in Notch mode, status-item pill in Menu Bar mode).
    var anchorProvider: (@MainActor () -> Anchor?)?
    /// Invoked before revealing the drag-to-snap strip so any open host collapses cleanly.
    var onBeforeSnapOverlay: (@MainActor () -> Void)?

    init(model: ActivityModel, powerLifecycle: SystemPowerLifecycle) {
        self.model = model
        self.powerLifecycle = powerLifecycle
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        model.windowDragSnap.capsuleRectProvider = { [weak self] in
            self?.anchorProvider?()?.rect
        }
        model.globalAudioOutput.start()
        bindObservers()
        syncAll()
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        cancellables.removeAll()
        hideOverlays()
        model.cameraMirror.close()
        model.keystrokeHUD.stop()
        model.terminal.stop()
        model.systemPulse.stop()
        model.windowDragSnap.stop()
        model.globalAudioOutput.stop()
        model.developerAPI.stop()
        model.cleaningLock.unlock()
    }

    func handlePowerSuspended(_ suspended: Bool) {
        guard isStarted else { return }
        if suspended {
            hideOverlays()
            model.cameraMirror.close()
            model.keystrokeHUD.pauseForSleep()
            model.terminal.stop()
            model.systemPulse.stop()
            model.windowDragSnap.pauseForSleep()
            model.globalAudioOutput.stop()
            model.developerAPI.stop()
            model.cleaningLock.unlock()
        } else {
            model.globalAudioOutput.start()
            model.keystrokeHUD.resumeAfterWake()
            model.windowDragSnap.resumeAfterWake()
            if model.developerAPI.isEnabled {
                model.developerAPI.start()
            }
            syncAll()
        }
    }

    func syncAll() {
        syncTeleprompterOverlay()
        syncCameraMirrorOverlay()
        syncKeystrokeHUDOverlay()
        syncSnapZoneOverlay()
    }

    private func hideOverlays() {
        wasTeleprompterVisible = false
        wasCameraMirrorOpen = false
        teleprompterOverlay.hide()
        cameraMirrorOverlay.hide()
        keystrokeOverlay.hide()
        snapZoneOverlay.hide()
    }

    private func resolvedAnchor() -> Anchor? {
        if let anchor = anchorProvider?() {
            return anchor
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return cameraCenterAnchor(for: screen)
    }

    /// Always resolves to the top-center MacBook camera / notch axis of the active screen,
    /// so overlays like Teleprompter, Camera Mirror, and the Window Snap strip never appear
    /// awkwardly off to the far right underneath the Menu Bar Pill icon.
    private func cameraCenterAnchor(for preferredScreen: NSScreen? = nil) -> Anchor? {
        guard let screen = preferredScreen ?? anchorProvider?()?.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return nil
        }
        let matchedDisplay = DisplayResolver.connectedDisplays().first { display in
            DisplayResolver.screen(for: display.id) === screen
        }
        let notchWidth: CGFloat = matchedDisplay?.notchWidth ?? 184
        let height: CGFloat = {
            if let display = matchedDisplay, display.hasNotch, display.safeAreaTop > 0 {
                return display.safeAreaTop
            }
            let menuBarHeight = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
            return menuBarHeight > 0 ? menuBarHeight : 32
        }()
        let rect = CGRect(
            x: (screen.frame.midX - notchWidth / 2).rounded(),
            y: (screen.frame.maxY - height).rounded(),
            width: notchWidth.rounded(),
            height: height.rounded()
        )
        return Anchor(screen: screen, rect: rect)
    }

    private func isVisibleForOverlays() -> Bool {
        isStarted && !model.isFullscreenHidden && !powerLifecycle.isSuspended
    }

    private func bindObservers() {
        let nc = NotificationCenter.default
        nc.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncAll() }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncAll() }
            .store(in: &cancellables)

        model.teleprompter.$isVisible
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$panelWidth
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$panelHeight
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$stealthFromScreenShare
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)
        model.teleprompter.$selectedScriptID
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncTeleprompterOverlay() }
            .store(in: &cancellables)

        model.cameraMirror.$isOpen
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCameraMirrorOverlay() }
            .store(in: &cancellables)
        model.cameraMirror.$permissionState
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCameraMirrorOverlay() }
            .store(in: &cancellables)
        model.cameraMirror.$errorMessage
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncCameraMirrorOverlay() }
            .store(in: &cancellables)

        model.keystrokeHUD.$recentKeys
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncKeystrokeHUDOverlay() }
            .store(in: &cancellables)
        model.keystrokeHUD.$isEnabled
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncKeystrokeHUDOverlay() }
            .store(in: &cancellables)
        model.keystrokeHUD.$isSecureInputActive
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncKeystrokeHUDOverlay() }
            .store(in: &cancellables)

        model.windowDragSnap.$isDraggingNearNotch
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSnapZoneOverlay() }
            .store(in: &cancellables)
        model.windowDragSnap.$hoveredZone
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSnapZoneOverlay() }
            .store(in: &cancellables)

        model.globalAudioOutput.$isAudioOutputActive
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                guard let self else { return }
                if !active {
                    self.model.media.clearSynthesizedIfSilent()
                }
            }
            .store(in: &cancellables)
    }

    private func syncTeleprompterOverlay() {
        let visible = isVisibleForOverlays() && model.teleprompter.isVisible
        defer { wasTeleprompterVisible = visible }
        guard visible, let anchor = cameraCenterAnchor() else {
            teleprompterOverlay.hide()
            return
        }
        if !wasTeleprompterVisible {
            model.onDismissActiveHost?()
        }
        teleprompterOverlay.update(controller: model.teleprompter, on: anchor.screen, capsuleRect: anchor.rect)
    }

    private func syncCameraMirrorOverlay() {
        let open = isVisibleForOverlays() && model.cameraMirror.isOpen
        defer { wasCameraMirrorOpen = open }
        guard open, let anchor = cameraCenterAnchor() else {
            cameraMirrorOverlay.hide()
            return
        }
        if !wasCameraMirrorOpen {
            model.onDismissActiveHost?()
        }
        cameraMirrorOverlay.update(controller: model.cameraMirror, on: anchor.screen, capsuleRect: anchor.rect)
    }

    private func syncKeystrokeHUDOverlay() {
        guard isVisibleForOverlays(),
              model.keystrokeHUD.isEnabled,
              !model.keystrokeHUD.isSecureInputActive,
              !model.keystrokeHUD.recentKeys.isEmpty,
              let anchor = resolvedAnchor() else {
            keystrokeOverlay.hide()
            return
        }
        keystrokeOverlay.update(controller: model.keystrokeHUD, on: anchor.screen)
    }

    private func syncSnapZoneOverlay() {
        guard isVisibleForOverlays(),
              model.windowDragSnap.isEnabled,
              model.windowDragSnap.isDraggingNearNotch,
              let anchor = cameraCenterAnchor() else {
            snapZoneOverlay.hide()
            return
        }
        onBeforeSnapOverlay?()
        snapZoneOverlay.update(monitor: model.windowDragSnap, on: anchor.screen, capsuleRect: anchor.rect)
    }
}
