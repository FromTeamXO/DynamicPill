import AppKit
import ApplicationServices
import SwiftUI

extension SettingsUtilitiesPane {
    var keystrokeHUDCard: some View {
        let trusted = AXIsProcessTrusted() && !keystrokeHUD.permissionDenied
        let statusText = trusted
            ? "ACCESSIBILITY READY"
            : (keystrokeHUD.permissionDenied ? "PERMISSION DENIED" : "ACCESSIBILITY NEEDED")
        let statusColor = trusted ? CyberPalette.neonMint : CyberPalette.neonCoral

        return CyberGlassCard(
            title: "Keystroke HUD",
            subtitle: "Floating keycap display for demos — automatically hides in password fields.",
            icon: "keyboard.fill",
            accent: CyberPalette.auroraViolet,
            badge: keystrokeHUD.isEnabled ? "ON" : "OFF"
        ) {
            CyberToggleRow(
                icon: "command.square.fill",
                title: "Enable Keystroke HUD",
                subtitle: "Off by default; pauses immediately when Secure Input is active.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { keystrokeHUD.isEnabled },
                    set: { keystrokeHUD.setEnabled($0) }
                )
            )

            CyberToggleRow(
                icon: "character.cursor.ibeam",
                title: "Show plain characters",
                subtitle: "Off keeps only shortcut chords and special keys visible.",
                accent: CyberPalette.neonSky,
                isOn: $keystrokeHUD.showPlainCharacters
            )

            HStack(spacing: 8) {
                CyberStatusChip(
                    text: statusText,
                    color: statusColor,
                    icon: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                )
                if keystrokeHUD.isSecureInputActive {
                    CyberStatusChip(
                        text: "SECURE INPUT ACTIVE",
                        color: CyberPalette.neonAmber,
                        icon: "lock.shield.fill"
                    )
                }
                Spacer()
                if !trusted {
                    CyberPillButton("Open Accessibility Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        keystrokeHUD.openAccessibilitySettings()
                    }
                }
            }
        }
    }

    var terminalCard: some View {
        let shellName = URL(fileURLWithPath: terminal.currentShell).lastPathComponent
        return CyberGlassCard(
            title: "Notch Terminal",
            subtitle: "On-demand interactive PTY shell — never spawns until started.",
            icon: "terminal.fill",
            accent: CyberPalette.neonMint,
            badge: terminal.isRunning ? "RUNNING" : "IDLE"
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(text: shellName, color: CyberPalette.auroraCyan, icon: "terminal")
                CyberStatusChip(
                    text: terminal.isRunning ? "RUNNING" : "STOPPED",
                    color: terminal.isRunning ? CyberPalette.neonMint : Color.white.opacity(0.55)
                )
                Spacer()
                CyberPillButton(
                    terminal.isRunning ? "Stop Shell" : "Start Shell",
                    icon: terminal.isRunning ? "stop.fill" : "play.fill",
                    accent: terminal.isRunning ? CyberPalette.neonCoral : CyberPalette.neonMint,
                    style: terminal.isRunning ? .destructive : .primary
                ) {
                    if terminal.isRunning {
                        terminal.stop()
                    } else {
                        terminal.start()
                    }
                }
            }

            if let error = terminal.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    var cameraGuardCard: some View {
        CyberGlassCard(
            title: "Camera Guard",
            subtitle: "Logs camera activation events using public macOS sensor notifications.",
            icon: "video.badge.checkmark",
            accent: CyberPalette.neonAmber,
            badge: cameraGuard.isCameraInUse ? "ACTIVE" : (cameraGuard.isEnabled ? "WATCHING" : "OFF")
        ) {
            CyberToggleRow(
                icon: "eye.trianglebadge.exclamationmark",
                title: "Enable Camera Guard alerts",
                subtitle: "Alerts only when toggled on; never accesses camera video frames.",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { cameraGuard.isEnabled },
                    set: { cameraGuard.setEnabled($0) }
                )
            )

            Text(cameraGuard.capabilityNote)
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))

            HStack(spacing: 8) {
                CyberStatusChip(
                    text: cameraGuard.isCameraInUse ? "CAMERA ACTIVE" : "IDLE",
                    color: cameraGuard.isCameraInUse ? CyberPalette.neonMint : Color.white.opacity(0.55)
                )
                CyberStatusChip(
                    text: "\(cameraGuard.events.count) events",
                    color: CyberPalette.neonSky
                )
                Spacer()
                CyberPillButton("Clear Log", icon: "trash", accent: CyberPalette.neonCoral) {
                    cameraGuard.clearLog()
                }
                .disabled(cameraGuard.events.isEmpty)
                .opacity(cameraGuard.events.isEmpty ? 0.5 : 1.0)
                CyberPillButton("Open Privacy Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                    cameraGuard.openCameraPrivacySettings()
                }
            }
        }
    }

    var idleAnimationCard: some View {
        CyberGlassCard(
            title: "Closed-Notch Idle Animation",
            subtitle: "Calm vector animation or safe JSON / Lottie spec fallback.",
            icon: "sparkles.tv",
            accent: CyberPalette.auroraPink
        ) {
            HStack(spacing: 12) {
                ZStack {
                    Capsule()
                        .fill(Color.black)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.7))
                    IdleNotchAnimationView(spec: idleAnimation.spec, isActive: true, size: 16)
                }
                .frame(width: 72, height: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(idleAnimation.spec.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                    CyberStatusChip(text: idleAnimation.spec.style.rawValue.uppercased(), color: CyberPalette.auroraPink)
                }

                Spacer()

                CyberPillButton("Import JSON / Lottie…", icon: "square.and.arrow.down", accent: CyberPalette.auroraPink, style: .primary) {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.allowedContentTypes = [.json]
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = idleAnimation.importFile(url: url)
                    }
                }

                CyberPillButton("Reset", icon: "arrow.counterclockwise", accent: CyberPalette.neonSky) {
                    idleAnimation.reset()
                }
            }

            if let error = idleAnimation.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    var menuBarHideCard: some View {
        CyberGlassCard(
            title: "Menu-Bar Icon Hiding",
            subtitle: "Bartender-style chevron & collapsible separator using public NSStatusItem APIs.",
            icon: "menubar.rectangle",
            accent: CyberPalette.auroraCyan,
            badge: menuBarSeparator.isEnabled ? (menuBarSeparator.iconsHidden ? "HIDDEN" : "SHOWN") : "OFF"
        ) {
            CyberToggleRow(
                icon: "eye.slash",
                title: "Enable Menu-Bar Separator",
                subtitle: "Off by default; removes both status items cleanly when turned off.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { menuBarSeparator.isEnabled },
                    set: { menuBarSeparator.setEnabled($0) }
                )
            )

            if menuBarSeparator.isEnabled {
                CyberToggleRow(
                    icon: "chevron.left.to.line",
                    title: "Hide left icons",
                    subtitle: "⌘-drag menu-bar icons left of the | separator to collapse them.",
                    accent: CyberPalette.neonSky,
                    isOn: Binding(
                        get: { menuBarSeparator.iconsHidden },
                        set: { menuBarSeparator.setHidden($0) }
                    )
                )

                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

                HStack(spacing: 8) {
                    Text("Auto-Rehide")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.90))
                    Spacer()
                    ForEach(MenuBarSeparatorController.autoRehidePresets, id: \.self) { seconds in
                        let selected = menuBarSeparator.autoRehideSeconds == seconds
                        let label = seconds == 0 ? "Off" : "\(seconds)s"
                        Button {
                            menuBarSeparator.setAutoRehideSeconds(seconds)
                        } label: {
                            Text(label)
                                .font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(selected ? CyberPalette.obsidian : Color.white.opacity(0.82))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(
                                    selected ? CyberPalette.neonSky : Color.white.opacity(0.07),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? CyberPalette.neonSky : Color.white.opacity(0.14), lineWidth: 0.7)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            } else {
                Text("Enable to place a | separator and chevron in the menu bar, then ⌘-drag icons left of | to hide them.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
            }
        }
    }

    var systemPulseCard: some View {
        let latest = systemPulse.latest
        let cpuText = latest.map { "\($0.cpuPercent)%" } ?? "—"
        let memText = latest.map { "\($0.memoryPercent)%" } ?? "—"
        let rxText = latest.map { SystemPulseController.formatThroughput(bytesPerSec: $0.rxBytesPerSec) } ?? "0 B/s"
        let txText = latest.map { SystemPulseController.formatThroughput(bytesPerSec: $0.txBytesPerSec) } ?? "0 B/s"

        return CyberGlassCard(
            title: "System Pulse",
            subtitle: "Live CPU, memory, and network stats via Mach & getifaddrs.",
            icon: "waveform.path.ecg",
            accent: CyberPalette.neonMint
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(text: "CPU \(cpuText)", color: CyberPalette.neonMint, icon: "cpu")
                CyberStatusChip(text: "RAM \(memText)", color: CyberPalette.neonSky, icon: "memorychip")
                CyberStatusChip(text: "Rx \(rxText)", color: CyberPalette.auroraCyan, icon: "arrow.down")
                CyberStatusChip(text: "Tx \(txText)", color: CyberPalette.neonAmber, icon: "arrow.up")
                Spacer()
            }

            HStack {
                CyberPillButton("Sample Now", icon: "arrow.clockwise", accent: CyberPalette.neonMint, style: .primary) {
                    systemPulse.sampleNow()
                }
                Text("Continuous polling runs only while Tools → Pulse is open.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
                Spacer()
            }
        }
    }

    var quietHoursCard: some View {
        let schedule = quietHours.schedule
        let startText = String(format: "%02d:%02d", schedule.startHour, schedule.startMinute)
        let endText = String(format: "%02d:%02d", schedule.endHour, schedule.endMinute)
        let isQuiet = quietHours.shouldSuppressAlert(priority: .normal)

        return CyberGlassCard(
            title: "Quiet Hours & FaceTime",
            subtitle: "Suppress non-critical notch alerts on schedule or manually.",
            icon: "moon.fill",
            accent: CyberPalette.auroraViolet,
            badge: isQuiet ? "QUIET" : nil
        ) {
            CyberToggleRow(
                icon: "bell.slash.fill",
                title: "Manual quiet mute",
                subtitle: "Suppresses normal alerts immediately.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { quietHours.manualQuietMode },
                    set: { quietHours.setManualQuietMode($0) }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "clock.badge.moon",
                title: "Scheduled quiet hours",
                subtitle: "Supports overnight (22:00 → 07:00) and same-day windows.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { schedule.isEnabled },
                    set: { enabled in
                        var updated = schedule
                        updated.isEnabled = enabled
                        quietHours.updateSchedule(updated)
                    }
                )
            )

            utilityStepperRow(
                label: "Start hour",
                valueText: startText,
                accent: CyberPalette.neonSky,
                canDecrement: true,
                canIncrement: true,
                onDecrement: {
                    var updated = schedule
                    updated.startHour = (schedule.startHour + 23) % 24
                    quietHours.updateSchedule(updated)
                },
                onIncrement: {
                    var updated = schedule
                    updated.startHour = (schedule.startHour + 1) % 24
                    quietHours.updateSchedule(updated)
                }
            )

            utilityStepperRow(
                label: "End hour",
                valueText: endText,
                accent: CyberPalette.neonSky,
                canDecrement: true,
                canIncrement: true,
                onDecrement: {
                    var updated = schedule
                    updated.endHour = (schedule.endHour + 23) % 24
                    quietHours.updateSchedule(updated)
                },
                onIncrement: {
                    var updated = schedule
                    updated.endHour = (schedule.endHour + 1) % 24
                    quietHours.updateSchedule(updated)
                }
            )

            CyberToggleRow(
                icon: "exclamationmark.triangle.fill",
                title: "Allow critical alerts only",
                subtitle: "Lets low-battery alerts break through quiet hours.",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { schedule.allowCriticalOnly },
                    set: { allow in
                        var updated = schedule
                        updated.allowCriticalOnly = allow
                        quietHours.updateSchedule(updated)
                    }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            Text(quietHours.callIslandNote)
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.54))

            HStack {
                CyberPillButton("Open FaceTime", icon: "video.fill", accent: CyberPalette.neonMint) {
                    quietHours.openFaceTime()
                }
                Spacer()
            }
        }
    }

    var hapticsAndAlertsCard: some View {
        CyberGlassCard(
            title: "Haptics & Alert Categories",
            subtitle: "Control trackpad haptic ticks and choose which notch alerts appear.",
            icon: "bell.badge.fill",
            accent: CyberPalette.neonMint
        ) {
            CyberToggleRow(
                icon: "hand.tap.fill",
                title: "Trackpad haptics",
                subtitle: "Subtle alignment and level-change ticks for notch interactions.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { haptics.hapticsEnabled },
                    set: { haptics.setHapticsEnabled($0) }
                )
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            ForEach(AlertCategory.allCases) { category in
                CyberToggleRow(
                    icon: category.symbol,
                    title: category.title,
                    accent: category == .trackChange ? CyberPalette.auroraPink : CyberPalette.neonSky,
                    isOn: Binding(
                        get: { haptics.isAlertEnabled(category) },
                        set: { haptics.setAlertEnabled($0, for: category) }
                    )
                )
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            HStack {
                Spacer()
                CyberPillButton("Reset Defaults", icon: "arrow.counterclockwise", accent: CyberPalette.neonSky) {
                    haptics.resetDefaults()
                }
            }
        }
    }
}
