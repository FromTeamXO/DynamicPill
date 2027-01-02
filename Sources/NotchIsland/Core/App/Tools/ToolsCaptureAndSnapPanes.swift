import ApplicationServices
import SwiftUI

// MARK: - 5. Screen Capture

struct ScreenCaptureToolPane: View {
    @ObservedObject var screenCapture: ScreenCaptureController
    let tray: DropTrayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                ForEach(ScreenCaptureMode.allCases) { mode in
                    let label = mode == .fullScreen ? "Full" : mode.title
                    CaptureModeCard(
                        symbol: mode.symbol,
                        title: label,
                        isDisabled: screenCapture.isCapturing
                    ) {
                        Task { _ = await screenCapture.capture(mode: mode, tray: tray) }
                    }
                }
            }

            HStack(spacing: 7) {
                if screenCapture.isCapturing {
                    ProgressView().controlSize(.mini)
                    Text("Capturing screenshot…")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(PremiumPalette.amber)
                } else if let last = screenCapture.lastCapturedURL {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(PremiumPalette.sage)
                    Text(last.lastPathComponent)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 10.5))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    Text("Copies PNG to clipboard and stages it in File Tray.")
                        .font(.system(size: 9.8, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background { ObsidianCardSurface(cornerRadius: 11) }

            if let error = screenCapture.lastError, !error.isEmpty {
                errorCaption(error)
            }
        }
    }
}

private struct CaptureModeCard: View {
    let symbol: String
    let title: String
    let isDisabled: Bool
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(isHovered ? 0.12 : 0.06))
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(PremiumPalette.pearl)
                }
                .frame(width: 40, height: 40)

                Text(title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background {
                ObsidianCardSurface(
                    tint: isHovered ? PremiumPalette.pearl : nil,
                    elevated: isHovered,
                    cornerRadius: 14
                )
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}

// MARK: - 6. Window Snap (Mini Display Geometry Previews)

struct SnapToolPane: View {
    @ObservedObject var windowSnapper: WindowSnapper
    @ObservedObject var windowDragSnap: WindowDragSnapMonitor
    private let columns = [
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7)
    ]

    var body: some View {
        let needsPermission = windowSnapper.permissionDenied || windowDragSnap.permissionDenied || !AXIsProcessTrusted()

        VStack(alignment: .leading, spacing: 9) {
            LazyVGrid(columns: columns, spacing: 7) {
                ForEach(WindowSnapZone.allCases) { zone in
                    SnapZonePreviewTile(
                        zone: zone,
                        isSelected: windowSnapper.lastSnapZone == zone
                    ) {
                        _ = windowSnapper.snapFrontmostWindow(to: zone)
                    }
                }
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Drag window to notch")
                        .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text("Reveal magnetic snap strip near the top edge.")
                        .font(.system(size: 9.2, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
                Spacer(minLength: 4)
                Toggle(
                    "Drag window to notch",
                    isOn: Binding(get: { windowDragSnap.isEnabled }, set: { windowDragSnap.setEnabled($0) })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            if let error = windowSnapper.lastError, !error.isEmpty {
                errorCaption(error)
            }

            if needsPermission {
                ToolActionButton(title: "Open Accessibility Settings", symbol: "gearshape.fill", tint: PremiumPalette.amber) {
                    if windowDragSnap.permissionDenied {
                        windowDragSnap.openAccessibilitySettings()
                    } else {
                        windowSnapper.openAccessibilitySettings()
                    }
                }
            }
        }
    }
}

private struct SnapZonePreviewTile: View {
    let zone: WindowSnapZone
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                // Mini screen outline showing the target snap geometry
                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let highlight = zoneRect(in: CGSize(width: w, height: h))
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(PremiumPalette.obsidianBottom.opacity(0.65))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
                            )
                        RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                            .fill(isSelected || isHovered ? PremiumPalette.pearl : PremiumPalette.slateBlue.opacity(0.75))
                            .frame(width: highlight.width, height: highlight.height)
                            .offset(x: highlight.minX, y: highlight.minY)
                    }
                }
                .frame(width: 44, height: 28)

                Text(zone.title)
                    .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 4)
            .background {
                ObsidianCardSurface(
                    tint: isSelected ? PremiumPalette.slateBlue : (isHovered ? PremiumPalette.pearl : nil),
                    elevated: isSelected || isHovered,
                    cornerRadius: 12
                )
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }

    private func zoneRect(in size: CGSize) -> CGRect {
        let p: CGFloat = 2.5
        let iw = max(1, size.width - p * 2)
        let ih = max(1, size.height - p * 2)
        switch zone {
        case .leftHalf: return CGRect(x: p, y: p, width: iw * 0.48, height: ih)
        case .rightHalf: return CGRect(x: p + iw * 0.52, y: p, width: iw * 0.48, height: ih)
        case .topHalf: return CGRect(x: p, y: p, width: iw, height: ih * 0.46)
        case .bottomHalf: return CGRect(x: p, y: p + ih * 0.54, width: iw, height: ih * 0.46)
        case .maximize: return CGRect(x: p, y: p, width: iw, height: ih)
        case .center70: return CGRect(x: p + iw * 0.15, y: p + ih * 0.11, width: iw * 0.70, height: ih * 0.78)
        }
    }
}

// MARK: - 7. Shortcuts

struct ShortcutsToolPane: View {
    @ObservedObject var shortcuts: ShortcutsRunner

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("WORKFLOW RUNNER")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .tracking(0.75)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer()
                Button {
                    Task { await shortcuts.refresh() }
                } label: {
                    HStack(spacing: 4) {
                        if shortcuts.isRefreshing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        Text("Refresh")
                            .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(PremiumPalette.pearl)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PremiumPalette.cardElevated)
                            .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                    )
                }
                .buttonStyle(.plain)
                .disabled(shortcuts.isRefreshing)
                .focusEffectDisabled()
            }

            if let error = shortcuts.lastError, !error.isEmpty {
                errorCaption(error)
            }

            if !shortcuts.pinnedShortcuts.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("PINNED FAVORITES")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(PremiumPalette.inkTertiary)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(shortcuts.pinnedShortcuts, id: \.self) { name in
                            let isRunning = shortcuts.runningShortcut == name
                            HStack(spacing: 5) {
                                Button {
                                    Task { _ = await shortcuts.run(name) }
                                } label: {
                                    HStack(spacing: 5) {
                                        if isRunning {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(PremiumPalette.sage)
                                        }
                                        Text(name)
                                            .font(.system(size: 10.2, weight: .semibold, design: .rounded))
                                            .foregroundStyle(PremiumPalette.inkPrimary)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(shortcuts.runningShortcut != nil)
                                .focusEffectDisabled()

                                Button { shortcuts.togglePin(name) } label: {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(PremiumPalette.amber)
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 8)
                            .background { ObsidianCardSurface(tint: PremiumPalette.sage, elevated: true, cornerRadius: 11) }
                        }
                    }
                }
            }

            let unpinned = shortcuts.availableShortcuts.filter { !shortcuts.isPinned($0) }
            if shortcuts.availableShortcuts.isEmpty && shortcuts.pinnedShortcuts.isEmpty {
                emptyPlaceholder(symbol: "bolt.horizontal.circle", text: "Tap Refresh to discover Apple Shortcuts.")
            } else if !unpinned.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("AVAILABLE")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(unpinned, id: \.self) { name in
                                HStack(spacing: 7) {
                                    Button {
                                        Task { _ = await shortcuts.run(name) }
                                    } label: {
                                        HStack(spacing: 6) {
                                            if shortcuts.runningShortcut == name {
                                                ProgressView().controlSize(.mini)
                                            } else {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 8.5))
                                                    .foregroundStyle(PremiumPalette.pearl)
                                            }
                                            Text(name)
                                                .font(.system(size: 10.8, weight: .medium, design: .rounded))
                                                .foregroundStyle(PremiumPalette.inkPrimary)
                                                .lineLimit(1)
                                            Spacer(minLength: 2)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(shortcuts.runningShortcut != nil)
                                    .focusEffectDisabled()

                                    Button { shortcuts.togglePin(name) } label: {
                                        Image(systemName: "star")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(PremiumPalette.inkTertiary)
                                    }
                                    .buttonStyle(.plain)
                                    .focusEffectDisabled()
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background { ObsidianCardSurface(cornerRadius: 10) }
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                }
            }
        }
    }
}

// MARK: - 8. Clean Lock

struct CleaningLockToolPane: View {
    @ObservedObject var lock: KeyboardCleaningLock
    private let presets = [30, 60, 90]

    var body: some View {
        let needsPermission = lock.permissionDenied || !AXIsProcessTrusted()

        VStack(spacing: 10) {
            VStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill((lock.isLocked ? PremiumPalette.rose : PremiumPalette.amber).opacity(0.14))
                        .overlay(
                            Circle()
                                .strokeBorder((lock.isLocked ? PremiumPalette.rose : PremiumPalette.amber).opacity(0.32), lineWidth: 0.7)
                        )
                    Image(systemName: lock.isLocked ? "lock.fill" : "lock.shield.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(lock.isLocked ? PremiumPalette.rose : PremiumPalette.pearl)
                }
                .frame(width: 52, height: 52)

                VStack(spacing: 2.5) {
                    Text(lock.isLocked ? "Keyboard Locked · \(lock.remainingSeconds)s" : "Wipe Keyboard Safely")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text(
                        needsPermission
                            ? "Grant Accessibility so keystrokes can be paused safely."
                            : "Trackpad stays active while normal keys are ignored."
                    )
                    .font(.system(size: 9.8, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                    .multilineTextAlignment(.center)
                }

                HStack(spacing: 6) {
                    KeycapView(label: "⌘")
                    KeycapView(label: "⎋")
                    Text("emergency unlock")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background { ObsidianCardSurface(tint: lock.isLocked ? PremiumPalette.rose : nil, cornerRadius: 15) }

            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { seconds in
                    ToolPillButton(title: "\(seconds)s", tint: PremiumPalette.amber, isActive: lock.defaultDuration == seconds) {
                        lock.defaultDuration = seconds
                    }
                }
            }

            if needsPermission {
                ToolActionButton(title: "Open Accessibility Settings", symbol: "gearshape.fill", tint: PremiumPalette.amber) {
                    lock.openAccessibilitySettings()
                }
            }

            if lock.isLocked {
                ToolActionButton(title: "Unlock Keyboard (\(lock.remainingSeconds)s)", symbol: "lock.open.fill", tint: PremiumPalette.rose, isProminent: true) {
                    lock.unlock()
                }
            } else {
                ToolActionButton(title: "Start Cleaning Lock", symbol: "lock.fill", tint: PremiumPalette.pearl, isProminent: true) {
                    _ = lock.start()
                }
            }
        }
    }
}
