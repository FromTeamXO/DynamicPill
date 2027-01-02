import ApplicationServices
import SwiftUI

extension SettingsUtilitiesPane {
    var cameraMirrorCard: some View {
        let statusText: String
        let statusColor: Color
        switch cameraMirror.permissionState {
        case .authorized:
            statusText = "AUTHORIZED"
            statusColor = CyberPalette.neonMint
        case .denied:
            statusText = "PERMISSION DENIED"
            statusColor = CyberPalette.neonCoral
        case .notDetermined:
            statusText = "ON DEMAND"
            statusColor = CyberPalette.neonSky
        }

        return CyberGlassCard(
            title: "Camera Mirror",
            subtitle: "Pre-call mirrored preview below the notch; closes LED immediately.",
            icon: "camera.fill",
            accent: CyberPalette.auroraCyan,
            badge: cameraMirror.isOpen ? "OPEN" : nil
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(text: statusText, color: statusColor)
                Spacer()
                if cameraMirror.permissionState == .denied {
                    CyberPillButton("Open Camera Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        cameraMirror.openCameraSettings()
                    }
                }
            }

            if let error = cameraMirror.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            HStack {
                CyberPillButton(
                    cameraMirror.isOpen ? "Close Mirror" : "Open Mirror",
                    icon: cameraMirror.isOpen ? "video.slash.fill" : "camera.fill",
                    accent: CyberPalette.auroraCyan,
                    style: cameraMirror.isOpen ? .glass : .primary
                ) {
                    cameraMirror.toggle()
                }
                Spacer()
            }
        }
    }

    var windowSnappingCard: some View {
        let trusted = AXIsProcessTrusted() && !windowSnapper.permissionDenied
        let statusText = trusted
            ? "ACCESSIBILITY READY"
            : (windowSnapper.permissionDenied ? "PERMISSION DENIED" : "ACCESSIBILITY NEEDED")
        let statusColor = trusted ? CyberPalette.neonMint : CyberPalette.neonCoral

        return CyberGlassCard(
            title: "Window Snapping",
            subtitle: "Snap the frontmost window via Accessibility — zero polling.",
            icon: "uiwindow.split.2x1",
            accent: CyberPalette.auroraViolet
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(
                    text: statusText,
                    color: statusColor,
                    icon: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                )
                Spacer()
                if !trusted {
                    CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        windowSnapper.openAccessibilitySettings()
                    }
                }
            }

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ],
                spacing: 8
            ) {
                ForEach(WindowSnapZone.allCases) { zone in
                    Button {
                        _ = windowSnapper.snapFrontmostWindow(to: zone)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: zone.symbol)
                                .font(.system(size: 11, weight: .semibold))
                            Text(zone.title)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.white.opacity(0.90))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .padding(.horizontal, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(CyberPalette.auroraViolet.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(CyberPalette.auroraViolet.opacity(0.28), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let error = windowSnapper.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "arrow.up.to.line.compact",
                title: "Drag window to top notch to snap",
                subtitle: "Opt-in passive drag monitor reveals the 6-zone Obsidian Titanium strip.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { windowDragSnap.isEnabled },
                    set: { windowDragSnap.setEnabled($0) }
                )
            )
            if windowDragSnap.permissionDenied {
                HStack {
                    CyberStatusChip(text: "PERMISSION DENIED", color: CyberPalette.neonCoral, icon: "exclamationmark.shield.fill")
                    Spacer()
                    CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        windowDragSnap.openAccessibilitySettings()
                    }
                }
            }
        }
    }

    var screenCaptureCard: some View {
        CyberGlassCard(
            title: "One-Tap Screen Capture",
            subtitle: "Captures directly to clipboard and File Shelf via /usr/sbin/screencapture.",
            icon: "camera.viewfinder",
            accent: CyberPalette.neonSky,
            badge: screenCapture.isCapturing ? "CAPTURING" : nil
        ) {
            HStack(spacing: 8) {
                ForEach(ScreenCaptureMode.allCases) { mode in
                    CyberPillButton(
                        mode.title,
                        icon: mode.symbol,
                        accent: CyberPalette.neonSky,
                        style: mode == .selection ? .primary : .glass
                    ) {
                        Task { _ = await screenCapture.capture(mode: mode, tray: model.tray) }
                    }
                    .disabled(screenCapture.isCapturing)
                    .opacity(screenCapture.isCapturing ? 0.55 : 1.0)
                }
                if screenCapture.isCapturing {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
            }

            if let error = screenCapture.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }
}
