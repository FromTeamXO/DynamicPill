import AppKit
import AVFoundation
import Combine
import SwiftUI

private final class CameraMirrorPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages a borderless, non-activating pre-call Camera Mirror preview below the notch.
/// Uses pure Obsidian Titanium chrome — zero `.blur()`, zero `CIFilter`, zero `.shadow(radius:)`,
/// zero `.mask`. Immediately orders out when closed for 0% idle CPU.
@MainActor
final class CameraMirrorOverlayController {
    static let panelSize = CGSize(width: 280, height: 210)

    nonisolated(unsafe) private var panel: CameraMirrorPanel?
    private weak var boundController: CameraMirrorController?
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
                existing.orderOut(nil)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    existing.orderOut(nil)
                }
            }
        }
    }

    func update(controller: CameraMirrorController, on screen: NSScreen, capsuleRect: CGRect) {
        lastScreen = screen
        lastCapsuleRect = capsuleRect
        bindIfNeeded(controller: controller)

        guard controller.isOpen else {
            hide()
            return
        }

        let frame = resolvedFrame(on: screen, capsuleRect: capsuleRect)
        let targetPanel = ensurePanel(for: controller, frame: frame)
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

    private func bindIfNeeded(controller: CameraMirrorController) {
        guard boundController !== controller else { return }
        cancellables.removeAll()
        boundController = controller
        if let existing = panel {
            existing.contentView = nil
        }

        controller.$isOpen
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak controller] open in
                guard let self, let controller else { return }
                if open {
                    if let screen = self.lastScreen, let rect = self.lastCapsuleRect {
                        self.update(controller: controller, on: screen, capsuleRect: rect)
                    }
                } else {
                    self.hide()
                }
            }
            .store(in: &cancellables)
    }

    private func resolvedFrame(on screen: NSScreen, capsuleRect: CGRect) -> CGRect {
        let size = Self.panelSize
        let visible = screen.visibleFrame
        let rawX = capsuleRect.midX - size.width * 0.5
        let clampedX = min(max(visible.minX + 8, rawX), max(visible.minX + 8, visible.maxX - size.width - 8))
        let rawY = capsuleRect.minY - 8 - size.height
        let clampedY = max(visible.minY + 8, rawY)
        return CGRect(x: clampedX.rounded(), y: clampedY.rounded(), width: size.width, height: size.height)
    }

    private func ensurePanel(for controller: CameraMirrorController, frame: CGRect) -> CameraMirrorPanel {
        if let panel {
            if panel.contentView == nil {
                let host = NSHostingView(rootView: CameraMirrorOverlayView(controller: controller))
                host.sizingOptions = []
                host.wantsLayer = true
                host.frame = CGRect(origin: .zero, size: frame.size)
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
            }
            return panel
        }

        let newPanel = CameraMirrorPanel(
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
        newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 4)
        newPanel.collectionBehavior = [.transient, .moveToActiveSpace, .ignoresCycle, .fullScreenAuxiliary]

        let host = NSHostingView(rootView: CameraMirrorOverlayView(controller: controller))
        host.sizingOptions = []
        host.wantsLayer = true
        host.frame = CGRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        newPanel.contentView = host

        self.panel = newPanel
        return newPanel
    }
}

private struct CameraMirrorOverlayView: View {
    @ObservedObject var controller: CameraMirrorController
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let innerShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

        ZStack {
            ObsidianTitaniumSurface(
                tint: PremiumPalette.pearl,
                tintStrength: 0.08,
                cornerRadius: 22,
                lineWidth: 0.65,
                isHovered: isHovered
            )

            ZStack {
                contentLayer

                VStack {
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(controller.isRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                                .frame(width: 5, height: 5)
                            Text("MIRROR")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .tracking(0.8)
                                .foregroundStyle(PremiumPalette.inkPrimary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.46), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))

                        Spacer()

                        Button {
                            controller.close()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(PremiumPalette.inkPrimary)
                                .frame(width: 22, height: 22)
                                .background(Color.black.opacity(isHovered ? 0.62 : 0.42), in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(isHovered ? 0.28 : 0.14), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                        .opacity(isHovered ? 1.0 : 0.72)
                        .accessibilityLabel("Close Camera Mirror")
                    }
                    .padding(8)

                    Spacer()
                }
            }
            .clipShape(innerShape)
            .overlay(innerShape.strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
            .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { hovering in
            isHovered = hovering
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var contentLayer: some View {
        switch controller.permissionState {
        case .authorized:
            if let errorMessage = controller.errorMessage {
                fallbackView(
                    symbol: "video.slash.fill",
                    symbolTint: PremiumPalette.rose,
                    title: "Camera Unavailable",
                    subtitle: errorMessage,
                    showSettingsButton: false
                )
            } else {
                CameraPreviewLayerView(session: controller.session, isRunning: controller.isRunning)
                    .background(PremiumPalette.obsidianBottom)
            }
        case .denied:
            fallbackView(
                symbol: "video.slash.fill",
                symbolTint: PremiumPalette.rose,
                title: "Camera Access Off",
                subtitle: "Enable camera access in System Settings to preview Mirror.",
                showSettingsButton: true
            )
        case .notDetermined:
            fallbackView(
                symbol: "camera.fill",
                symbolTint: PremiumPalette.slateBlue,
                title: "Camera Mirror",
                subtitle: "Allow camera access when prompted to show a mirrored preview.",
                showSettingsButton: false
            )
        }
    }

    private func fallbackView(
        symbol: String,
        symbolTint: Color,
        title: String,
        subtitle: String,
        showSettingsButton: Bool
    ) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(symbolTint.opacity(0.14))
                    .frame(width: 38, height: 38)
                Circle()
                    .strokeBorder(symbolTint.opacity(0.32), lineWidth: 0.6)
                    .frame(width: 38, height: 38)
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(symbolTint)
            }

            Text(title)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(PremiumPalette.inkSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 18)

            if showSettingsButton {
                Button {
                    controller.openCameraSettings()
                } label: {
                    Text("Open Camera Settings")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.obsidianBottom)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(PremiumPalette.pearl, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PremiumPalette.obsidianBottom)
    }
}

private struct CameraPreviewLayerView: NSViewRepresentable {
    let session: AVCaptureSession
    let isRunning: Bool

    func makeNSView(context: Context) -> MirroredPreviewNSView {
        let view = MirroredPreviewNSView(session: session)
        view.applyMirroring()
        return view
    }

    func updateNSView(_ nsView: MirroredPreviewNSView, context: Context) {
        if nsView.previewLayer.session !== session {
            nsView.previewLayer.session = session
        }
        nsView.applyMirroring()
    }
}

private final class MirroredPreviewNSView: NSView {
    let previewLayer: AVCaptureVideoPreviewLayer

    init(session: AVCaptureSession) {
        self.previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        previewLayer.videoGravity = .resizeAspectFill
        layer = previewLayer
        wantsLayer = true
        applyMirroring()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
        applyMirroring()
    }

    func applyMirroring() {
        guard let connection = previewLayer.connection, connection.isVideoMirroringSupported else {
            return
        }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
    }
}
