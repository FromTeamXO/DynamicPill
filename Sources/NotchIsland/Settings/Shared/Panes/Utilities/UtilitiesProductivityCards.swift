import ApplicationServices
import SwiftUI

extension SettingsUtilitiesPane {
    var teleprompterCard: some View {
        CyberGlassCard(
            title: "Teleprompter",
            subtitle: "Below-camera scrolling script overlay with screen-share stealth.",
            icon: "text.viewfinder",
            accent: CyberPalette.neonSky,
            badge: teleprompter.isVisible ? "OPEN" : nil
        ) {
            utilityStepperRow(
                label: "Speed",
                valueText: "\(Int(teleprompter.speedWPM.rounded())) WPM",
                accent: CyberPalette.neonSky,
                canDecrement: teleprompter.speedWPM > TeleprompterController.speedRange.lowerBound,
                canIncrement: teleprompter.speedWPM < TeleprompterController.speedRange.upperBound,
                onDecrement: {
                    teleprompter.speedWPM = TeleprompterController.clampedSpeed(teleprompter.speedWPM - 15)
                },
                onIncrement: {
                    teleprompter.speedWPM = TeleprompterController.clampedSpeed(teleprompter.speedWPM + 15)
                }
            )

            utilityStepperRow(
                label: "Font size",
                valueText: "\(Int(teleprompter.fontSize.rounded())) pt",
                accent: CyberPalette.neonSky,
                canDecrement: teleprompter.fontSize > TeleprompterController.fontSizeRange.lowerBound,
                canIncrement: teleprompter.fontSize < TeleprompterController.fontSizeRange.upperBound,
                onDecrement: {
                    teleprompter.fontSize = TeleprompterController.clampedFontSize(teleprompter.fontSize - 2)
                },
                onIncrement: {
                    teleprompter.fontSize = TeleprompterController.clampedFontSize(teleprompter.fontSize + 2)
                }
            )

            HStack(spacing: 12) {
                Text("Opacity")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.90))
                    .frame(width: 140, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { teleprompter.opacity },
                        set: { teleprompter.opacity = TeleprompterController.clampedOpacity($0) }
                    ),
                    in: TeleprompterController.opacityRange,
                    step: 0.01
                )
                .tint(CyberPalette.neonSky)
                CyberStatusChip(
                    text: "\(Int((teleprompter.opacity * 100).rounded()))%",
                    color: CyberPalette.neonSky
                )
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "eye.slash.fill",
                title: "Hide from screen share",
                subtitle: "Sets window sharingType to none during calls and recordings.",
                accent: CyberPalette.auroraViolet,
                isOn: $teleprompter.stealthFromScreenShare
            )

            HStack {
                CyberPillButton(
                    teleprompter.isVisible ? "Hide Teleprompter" : "Open Teleprompter",
                    icon: teleprompter.isVisible ? "eye.slash.fill" : "play.rectangle.fill",
                    accent: CyberPalette.neonSky,
                    style: teleprompter.isVisible ? .glass : .primary
                ) {
                    teleprompter.toggleVisibility()
                }
                Spacer()
            }
        }
    }

    var focusStudioCard: some View {
        CyberGlassCard(
            title: "Focus Studio",
            subtitle: "Pomodoro cadence, audio cues, and daily focus streak.",
            icon: "timer",
            accent: CyberPalette.neonAmber
        ) {
            HStack(spacing: 8) {
                CyberStatusChip(
                    text: "\(focusTimer.todayFocusMinutes)m today",
                    color: CyberPalette.neonAmber,
                    icon: "clock.fill"
                )
                CyberStatusChip(
                    text: "\(focusTimer.currentStreakDays)d streak",
                    color: CyberPalette.neonMint,
                    icon: "flame.fill"
                )
                Spacer()
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "arrow.triangle.2.circlepath",
                title: "Auto-cycle breaks",
                subtitle: "Advances to short or long break after focus sessions complete.",
                accent: CyberPalette.neonAmber,
                isOn: $focusTimer.autoCycle
            )

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            CyberToggleRow(
                icon: "speaker.wave.2.fill",
                title: "Completion sound",
                subtitle: "Plays a subtle chime when a focus or break countdown ends.",
                accent: CyberPalette.neonMint,
                isOn: $focusTimer.playCompletionSound
            )
        }
    }

    var shortcutsCard: some View {
        let pinnedList = shortcuts.availableShortcuts.filter { shortcuts.isPinned($0) }
        let unpinnedList = shortcuts.availableShortcuts.filter { !shortcuts.isPinned($0) }
        let ordered = pinnedList + unpinnedList

        return CyberGlassCard(
            title: "Apple Shortcuts",
            subtitle: "On-demand discovery and 1-tap runner — zero background polling.",
            icon: "bolt.square.fill",
            accent: CyberPalette.neonMint,
            badge: shortcuts.runningShortcut != nil ? "RUNNING" : nil
        ) {
            HStack(spacing: 10) {
                CyberPillButton(
                    shortcuts.isRefreshing ? "Refreshing…" : "Refresh Shortcuts",
                    icon: "arrow.clockwise",
                    accent: CyberPalette.neonMint,
                    style: .glass
                ) {
                    Task { await shortcuts.refresh() }
                }
                .disabled(shortcuts.isRefreshing)
                .opacity(shortcuts.isRefreshing ? 0.6 : 1.0)

                if shortcuts.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }
                Spacer()
            }

            if let error = shortcuts.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            if ordered.isEmpty {
                Text("Click Refresh Shortcuts to discover your macOS Shortcuts.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                ForEach(ordered, id: \.self) { name in
                    shortcutRow(name)
                }
            }
        }
    }

    private func shortcutRow(_ name: String) -> some View {
        let pinned = shortcuts.isPinned(name)
        let isRunningThis = shortcuts.runningShortcut == name
        let busy = shortcuts.runningShortcut != nil

        return HStack(spacing: 8) {
            Image(systemName: pinned ? "pin.fill" : "bolt.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pinned ? CyberPalette.neonAmber : CyberPalette.neonMint.opacity(0.80))
                .frame(width: 18)

            Text(name)
                .font(.system(size: 12.5, weight: pinned ? .semibold : .regular))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 6)

            CyberPillButton(
                pinned ? "Unpin" : "Pin",
                icon: pinned ? "pin.slash" : "pin",
                accent: pinned ? CyberPalette.neonAmber : CyberPalette.neonSky
            ) {
                shortcuts.togglePin(name)
            }

            CyberPillButton(
                isRunningThis ? "Running…" : "Run",
                icon: isRunningThis ? nil : "play.fill",
                accent: CyberPalette.neonMint,
                style: pinned ? .primary : .glass
            ) {
                Task { _ = await shortcuts.run(name) }
            }
            .disabled(busy)
            .opacity(busy && !isRunningThis ? 0.50 : 1.0)
        }
        .padding(.vertical, 2)
    }

    var cleaningLockCard: some View {
        let trusted = AXIsProcessTrusted() && !cleaningLock.permissionDenied
        let statusText = trusted
            ? "ACCESSIBILITY READY"
            : (cleaningLock.permissionDenied ? "PERMISSION DENIED" : "ACCESSIBILITY NEEDED")
        let statusColor = trusted ? CyberPalette.neonMint : CyberPalette.neonCoral

        return CyberGlassCard(
            title: "Keyboard Cleaning Lock",
            subtitle: "Temporarily blocks keystrokes while keeping your trackpad active.",
            icon: "keyboard.badge.eye",
            accent: CyberPalette.auroraViolet,
            badge: cleaningLock.isLocked ? "LOCKED" : nil
        ) {
            HStack(spacing: 10) {
                CyberStatusChip(
                    text: statusText,
                    color: statusColor,
                    icon: trusted ? "checkmark.shield.fill" : "exclamationmark.shield.fill"
                )
                Spacer()
                if !trusted {
                    CyberPillButton(
                        "Open Accessibility Settings",
                        icon: "gear",
                        accent: CyberPalette.neonAmber
                    ) {
                        cleaningLock.openAccessibilitySettings()
                    }
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            utilityStepperRow(
                label: "Default duration",
                valueText: "\(cleaningLock.defaultDuration)s",
                accent: CyberPalette.auroraViolet,
                canDecrement: cleaningLock.defaultDuration > KeyboardCleaningLock.minDurationSeconds,
                canIncrement: cleaningLock.defaultDuration < KeyboardCleaningLock.maxDurationSeconds,
                onDecrement: {
                    cleaningLock.defaultDuration = KeyboardCleaningLock.clampedDuration(cleaningLock.defaultDuration - 15)
                },
                onIncrement: {
                    cleaningLock.defaultDuration = KeyboardCleaningLock.clampedDuration(cleaningLock.defaultDuration + 15)
                }
            )

            HStack(spacing: 10) {
                if cleaningLock.isLocked {
                    CyberPillButton(
                        "Unlock Now",
                        icon: "lock.open.fill",
                        accent: CyberPalette.neonMint,
                        style: .primary
                    ) {
                        cleaningLock.unlock()
                    }
                } else {
                    CyberPillButton(
                        "Lock Now",
                        icon: "lock.fill",
                        accent: CyberPalette.auroraViolet,
                        style: .primary
                    ) {
                        _ = cleaningLock.start()
                    }
                }
                Text("Press ⌘⎋ anytime to unlock immediately.")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.54))
                Spacer()
            }
        }
    }

    var calendarCard: some View {
        let statusText: String
        let statusColor: Color
        switch calendar.accessState {
        case .authorized:
            statusText = "AUTHORIZED"
            statusColor = CyberPalette.neonMint
        case .denied:
            statusText = "ACCESS DENIED"
            statusColor = CyberPalette.neonCoral
        case .notDetermined:
            statusText = "ON DEMAND"
            statusColor = CyberPalette.neonSky
        }

        return CyberGlassCard(
            title: "Calendar Up Next",
            subtitle: "Read-only EventKit preview with one-tap meeting join.",
            icon: "calendar",
            accent: CyberPalette.neonSky,
            badge: (calendar.isEnabled && calendar.accessState == .authorized) ? "LIVE" : nil
        ) {
            CyberToggleRow(
                icon: "calendar.badge.clock",
                title: "Enable Calendar Up Next",
                subtitle: "Requests access only when toggled on; zero polling when off.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { calendar.isEnabled },
                    set: { calendar.setEnabled($0) }
                )
            )

            HStack(spacing: 8) {
                CyberStatusChip(text: statusText, color: statusColor)
                Spacer()
                if calendar.accessState == .denied {
                    CyberPillButton("Open Calendar Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        calendar.openCalendarSettings()
                    }
                } else if calendar.isEnabled && calendar.accessState == .authorized {
                    CyberPillButton("Refresh", icon: "arrow.clockwise", accent: CyberPalette.neonSky) {
                        calendar.refresh()
                    }
                }
            }

            if let error = calendar.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }

            if let next = calendar.nextEvent {
                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(next.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.94))
                            .lineLimit(1)
                        Text(next.relativeLabel(now: Date()))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.56))
                    }
                    Spacer(minLength: 8)
                    if next.meetingURL != nil {
                        CyberPillButton(
                            next.meetingProvider ?? "Join",
                            icon: "video.fill",
                            accent: CyberPalette.neonMint,
                            style: .primary
                        ) {
                            calendar.join(next)
                        }
                    }
                }
            }
        }
    }

    var remindersCard: some View {
        let statusText: String
        let statusColor: Color
        switch reminders.accessState {
        case .authorized:
            statusText = "AUTHORIZED"
            statusColor = CyberPalette.neonMint
        case .denied:
            statusText = "ACCESS DENIED"
            statusColor = CyberPalette.neonCoral
        case .notDetermined:
            statusText = "ON DEMAND"
            statusColor = CyberPalette.neonSky
        }

        return CyberGlassCard(
            title: "Apple Reminders",
            subtitle: "Opt-in EventKit due list and quick capture — zero polling.",
            icon: "checklist",
            accent: CyberPalette.neonSky,
            badge: (reminders.isEnabled && reminders.accessState == .authorized) ? "LIVE" : nil
        ) {
            CyberToggleRow(
                icon: "list.bullet.circle.fill",
                title: "Enable Apple Reminders",
                subtitle: "Requests permission only when toggled on.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { reminders.isEnabled },
                    set: { reminders.setEnabled($0) }
                )
            )

            HStack(spacing: 8) {
                CyberStatusChip(text: statusText, color: statusColor)
                CyberStatusChip(
                    text: "\(reminders.reminders.count) due",
                    color: CyberPalette.auroraCyan
                )
                Spacer()
                if reminders.accessState == .denied {
                    CyberPillButton("Open Reminders Settings", icon: "gear", accent: CyberPalette.neonAmber) {
                        reminders.openRemindersSettings()
                    }
                } else if reminders.isEnabled && reminders.accessState == .authorized {
                    CyberPillButton(
                        reminders.isRefreshing ? "Refreshing…" : "Refresh",
                        icon: "arrow.clockwise",
                        accent: CyberPalette.neonSky
                    ) {
                        reminders.refresh()
                    }
                    .disabled(reminders.isRefreshing)
                }
            }

            if let error = reminders.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }
}
