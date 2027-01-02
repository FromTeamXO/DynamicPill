import SwiftUI

// MARK: - 9. Calendar Up Next

struct CalendarToolPane: View {
    @ObservedObject var calendar: CalendarUpcomingController

    var body: some View {
        let now = Date()

        VStack(alignment: .leading, spacing: 9) {
            if !calendar.isEnabled {
                onboardingCard(
                    symbol: "calendar",
                    tint: PremiumPalette.sage,
                    title: "Calendar Up Next",
                    detail: "Preview your next meetings over 24h with 1-tap Zoom, Meet, or Teams links.",
                    actionTitle: "Enable Calendar"
                ) {
                    calendar.setEnabled(true)
                }
            } else {
                HStack(spacing: 6) {
                    Toggle("Calendar Up Next", isOn: Binding(get: { calendar.isEnabled }, set: { calendar.setEnabled($0) }))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    if calendar.accessState == .authorized {
                        IconCircleButton(symbol: "arrow.clockwise", tint: PremiumPalette.inkSecondary, size: 24, help: "Refresh") {
                            calendar.refresh()
                        }
                    }
                }

                if calendar.accessState == .denied {
                    ToolActionButton(title: "Open Calendar Settings", symbol: "gearshape.fill", tint: PremiumPalette.amber) {
                        calendar.openCalendarSettings()
                    }
                }

                if let error = calendar.lastError, !error.isEmpty {
                    errorCaption(error)
                }

                if calendar.accessState == .authorized {
                    if calendar.upcomingEvents.isEmpty {
                        emptyPlaceholder(symbol: "calendar.badge.checkmark", text: "Clear schedule for the next 24 hours.")
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 6) {
                                ForEach(calendar.upcomingEvents) { event in
                                    HStack(spacing: 9) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(event.meetingURL != nil ? PremiumPalette.sage : PremiumPalette.slateBlue)
                                            .frame(width: 3, height: 30)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(event.title.isEmpty ? "Untitled Event" : event.title)
                                                .font(.system(size: 11.2, weight: .semibold, design: .rounded))
                                                .foregroundStyle(PremiumPalette.inkPrimary)
                                                .lineLimit(1)
                                            HStack(spacing: 5) {
                                                statusPill(text: event.relativeLabel(now: now), tint: PremiumPalette.sage)
                                                if let provider = event.meetingProvider {
                                                    Text(provider)
                                                        .font(.system(size: 9.2, weight: .medium, design: .rounded))
                                                        .foregroundStyle(PremiumPalette.inkSecondary)
                                                }
                                            }
                                        }
                                        Spacer(minLength: 4)
                                        if event.meetingURL != nil {
                                            Button {
                                                calendar.join(event)
                                            } label: {
                                                Text("Join")
                                                    .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(PremiumPalette.obsidianBottom)
                                                    .padding(.horizontal, 11)
                                                    .padding(.vertical, 5)
                                                    .background(Capsule(style: .continuous).fill(PremiumPalette.pearl))
                                            }
                                            .buttonStyle(.plain)
                                            .focusEffectDisabled()
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 7)
                                    .background { ObsidianCardSurface(cornerRadius: 12) }
                                }
                            }
                        }
                        .frame(maxHeight: 170)
                    }
                }
            }
        }
    }
}

// MARK: - 10. Camera Mirror

struct MirrorToolPane: View {
    @ObservedObject var cameraMirror: CameraMirrorController
    let onOpenOverlay: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill((cameraMirror.isOpen ? PremiumPalette.sage : PremiumPalette.pearl).opacity(0.12))
                        .overlay(
                            Circle()
                                .strokeBorder((cameraMirror.isOpen ? PremiumPalette.sage : Color.white).opacity(0.24), lineWidth: 0.7)
                        )
                    Circle()
                        .fill(PremiumPalette.obsidianBottom)
                        .frame(width: 40, height: 40)
                    Image(systemName: cameraMirror.isOpen ? "video.fill" : "camera.aperture")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(cameraMirror.isOpen ? PremiumPalette.sage : PremiumPalette.pearl)
                }
                .frame(width: 62, height: 62)

                VStack(spacing: 2) {
                    Text(cameraMirror.isOpen ? "Mirror Active" : "Pre-Call Lens Check")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text("Closing immediately terminates capture and turns the LED off.")
                        .font(.system(size: 9.8, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background { ObsidianCardSurface(tint: cameraMirror.isOpen ? PremiumPalette.sage : nil, cornerRadius: 15) }

            if let error = cameraMirror.errorMessage, !error.isEmpty {
                errorCaption(error)
            }

            if cameraMirror.permissionState == .denied {
                ToolActionButton(title: "Open Camera Settings", symbol: "gearshape.fill", tint: PremiumPalette.amber) {
                    cameraMirror.openCameraSettings()
                }
            }

            ToolActionButton(
                title: cameraMirror.isOpen ? "Close Camera Mirror" : "Open Camera Mirror",
                symbol: cameraMirror.isOpen ? "video.slash.fill" : "video.fill",
                tint: cameraMirror.isOpen ? PremiumPalette.rose : PremiumPalette.pearl,
                isProminent: true
            ) {
                let opening = !cameraMirror.isOpen
                cameraMirror.toggle()
                if opening { onOpenOverlay() }
            }
        }
    }
}

// MARK: - 11. Camera Guard

struct CameraGuardToolPane: View {
    @ObservedObject var cameraGuard: CameraGuardController

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill((cameraGuard.isCameraInUse ? PremiumPalette.sage : PremiumPalette.inkTertiary).opacity(0.18))
                    Circle()
                        .fill(cameraGuard.isCameraInUse ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                        .frame(width: 9, height: 9)
                }
                .frame(width: 24, height: 24)

                VStack(alignment: .leading, spacing: 1) {
                    Text(cameraGuard.isCameraInUse ? "Camera Currently Active" : (cameraGuard.isEnabled ? "Watching Silently" : "Guard Disabled"))
                        .font(.system(size: 11.2, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text(cameraGuard.capabilityNote)
                        .font(.system(size: 8.8, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Toggle(
                    "Camera Guard",
                    isOn: Binding(get: { cameraGuard.isEnabled }, set: { cameraGuard.setEnabled($0) })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .padding(10)
            .background { ObsidianCardSurface(tint: cameraGuard.isCameraInUse ? PremiumPalette.sage : nil, cornerRadius: 13) }

            HStack(spacing: 6) {
                ToolActionButton(title: "Privacy Settings", symbol: "hand.raised.fill", tint: PremiumPalette.amber) {
                    cameraGuard.openCameraPrivacySettings()
                }
                ToolActionButton(title: "Clear Log", symbol: "trash", tint: PremiumPalette.inkSecondary) {
                    cameraGuard.clearLog()
                }
            }

            if cameraGuard.events.isEmpty {
                emptyPlaceholder(symbol: "camera.metering.none", text: "No camera activation events recorded yet.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4.5) {
                        ForEach(cameraGuard.events) { event in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(event.isActive ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                                    .frame(width: 6, height: 6)
                                Text(event.note)
                                    .font(.system(size: 10.2, weight: .medium, design: .rounded))
                                    .foregroundStyle(PremiumPalette.inkPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(event.timestamp, format: .dateTime.hour().minute().second())
                                    .font(.system(size: 9, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(PremiumPalette.inkTertiary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background { ObsidianCardSurface(cornerRadius: 9) }
                        }
                    }
                }
                .frame(maxHeight: 112)
            }
        }
    }
}

// MARK: - 12. Quiet Hours & FaceTime

struct QuietHoursToolPane: View {
    @ObservedObject var quietHours: FocusQuietHoursController

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Manual Quiet Mute")
                            .font(.system(size: 11.2, weight: .semibold, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkPrimary)
                        Text("Pause transient dropdown alerts right now.")
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                    }
                    Spacer()
                    Toggle(
                        "Manual Quiet Mute",
                        isOn: Binding(get: { quietHours.manualQuietMode }, set: { quietHours.setManualQuietMode($0) })
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.5)

                Toggle(
                    "Scheduled Quiet Hours",
                    isOn: Binding(
                        get: { quietHours.schedule.isEnabled },
                        set: { enabled in
                            var copy = quietHours.schedule
                            copy.isEnabled = enabled
                            quietHours.updateSchedule(copy)
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.2, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                HStack(spacing: 6) {
                    hourPill(title: "START", hour: quietHours.schedule.startHour, onMinus: { shiftHour(isStart: true, delta: -1) }, onPlus: { shiftHour(isStart: true, delta: 1) })
                    Image(systemName: "arrow.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    hourPill(title: "END", hour: quietHours.schedule.endHour, onMinus: { shiftHour(isStart: false, delta: -1) }, onPlus: { shiftHour(isStart: false, delta: 1) })
                }

                Toggle(
                    "Allow critical alerts only",
                    isOn: Binding(
                        get: { quietHours.schedule.allowCriticalOnly },
                        set: { allow in
                            var copy = quietHours.schedule
                            copy.allowCriticalOnly = allow
                            quietHours.updateSchedule(copy)
                        }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 9.8, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .padding(11)
            .background { ObsidianCardSurface(tint: quietHours.shouldSuppressAlert() ? PremiumPalette.amber : nil, cornerRadius: 14) }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "video.badge.waveform")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(quietHours.faceTimeRunning ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                    Text("FaceTime")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    statusPill(text: quietHours.faceTimeRunning ? "Running" : "Idle", tint: quietHours.faceTimeRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                }
                Text(quietHours.callIslandNote)
                    .font(.system(size: 8.8, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkTertiary)
                    .lineLimit(3)
                ToolActionButton(title: "Open FaceTime", symbol: "arrow.up.forward.app", tint: PremiumPalette.pearl) {
                    quietHours.openFaceTime()
                }
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 13) }
        }
        .onAppear { quietHours.refreshFaceTimePresence() }
    }

    private func hourPill(title: String, hour: Int, onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(PremiumPalette.inkTertiary)
            HStack(spacing: 5) {
                StepperButton(symbol: "minus", action: onMinus)
                Text(String(format: "%02d:00", hour))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)
                StepperButton(symbol: "plus", action: onPlus)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.035)))
    }

    private func shiftHour(isStart: Bool, delta: Int) {
        var copy = quietHours.schedule
        if isStart {
            copy.startHour = (copy.startHour + delta + 24) % 24
        } else {
            copy.endHour = (copy.endHour + delta + 24) % 24
        }
        quietHours.updateSchedule(copy)
    }
}
