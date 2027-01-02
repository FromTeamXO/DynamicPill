import ApplicationServices
import SwiftUI

enum ToolSection: String, CaseIterable, Identifiable {
    case focus
    case notes
    case prompter
    case remind
    case capture
    case snap
    case shortcuts
    case lock
    case calendar
    case mirror
    case cameraGuard
    case quiet
    case pulse
    case keys
    case shell
    case ai
    case api
    case menubar
    case idle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: "Focus Studio"
        case .notes: "Scratchpad"
        case .prompter: "Teleprompter"
        case .remind: "Reminders"
        case .capture: "Screen Capture"
        case .snap: "Window Snap"
        case .shortcuts: "Shortcuts"
        case .lock: "Clean Lock"
        case .calendar: "Calendar"
        case .mirror: "Camera Mirror"
        case .cameraGuard: "Camera Guard"
        case .quiet: "Quiet Hours"
        case .pulse: "System Pulse"
        case .keys: "Keystroke HUD"
        case .shell: "Terminal"
        case .ai: "AI Usage"
        case .api: "Local API"
        case .menubar: "Menu Bar Hide"
        case .idle: "Idle Animation"
        }
    }

    var localizationKey: String {
        switch self {
        case .focus: "Focus"
        case .notes: "Notes"
        case .prompter: "Teleprompter"
        case .remind: "Reminders"
        case .capture: "Screen Capture"
        case .snap: "Snap"
        case .shortcuts: "Shortcuts"
        case .lock: "Clean Lock"
        case .calendar: "Calendar"
        case .mirror: "Mirror"
        case .cameraGuard: "Camera Guard"
        case .quiet: "Quiet Hours"
        case .pulse: "System Pulse"
        case .keys: "Keystrokes"
        case .shell: "Terminal"
        case .ai: "AI Usage"
        case .api: "Dev API"
        case .menubar: "Menu Bar Hide"
        case .idle: "Idle Animation"
        }
    }

    var symbol: String {
        switch self {
        case .focus: "timer"
        case .notes: "note.text"
        case .prompter: "text.alignleft"
        case .remind: "checklist"
        case .capture: "camera.viewfinder"
        case .snap: "macwindow.on.rectangle"
        case .shortcuts: "bolt.horizontal.fill"
        case .lock: "lock.shield.fill"
        case .calendar: "calendar"
        case .mirror: "video.fill"
        case .cameraGuard: "eye.trianglebadge.exclamationmark"
        case .quiet: "moon.fill"
        case .pulse: "waveform.path.ecg"
        case .keys: "command"
        case .shell: "terminal.fill"
        case .ai: "sparkles"
        case .api: "network"
        case .menubar: "menubar.rectangle"
        case .idle: "circle.dotted"
        }
    }

    var accent: Color {
        switch self {
        case .focus: PremiumPalette.amber
        case .notes: PremiumPalette.champagne
        case .prompter: PremiumPalette.slateBlue
        case .remind: PremiumPalette.sage
        case .capture: PremiumPalette.pearl
        case .snap: PremiumPalette.slateBlue
        case .shortcuts: PremiumPalette.sage
        case .lock: PremiumPalette.rose
        case .calendar: PremiumPalette.sage
        case .mirror: PremiumPalette.sage
        case .cameraGuard: PremiumPalette.amber
        case .quiet: PremiumPalette.amber
        case .pulse: PremiumPalette.slateBlue
        case .keys: PremiumPalette.pearl
        case .shell: PremiumPalette.sage
        case .ai: PremiumPalette.champagne
        case .api: PremiumPalette.slateBlue
        case .menubar: PremiumPalette.pearl
        case .idle: PremiumPalette.champagne
        }
    }
}

private struct ToolCategoryGroup: Identifiable {
    let id: String
    let title: String
    let sections: [ToolSection]

    static let all: [ToolCategoryGroup] = [
        .init(id: "create", title: "FOCUS & CREATE", sections: [.focus, .notes, .prompter, .remind]),
        .init(id: "flow", title: "CAPTURE & FLOW", sections: [.capture, .snap, .shortcuts, .lock]),
        .init(id: "calls", title: "LIVE & CALLS", sections: [.calendar, .mirror, .cameraGuard, .quiet]),
        .init(id: "pro", title: "SYSTEM & PRO", sections: [.pulse, .keys, .shell, .ai, .api, .menubar, .idle])
    ]
}

// MARK: - Two-Level Studio Launchpad + Dedicated Tool Canvas

struct ToolsTabView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var localization: LocalizationSettings
    @ObservedObject var focusTimer: FocusTimerController
    @ObservedObject var scratchpad: ScratchpadStore
    @ObservedObject var teleprompter: TeleprompterController
    @ObservedObject var reminders: RemindersController
    @ObservedObject var windowSnapper: WindowSnapper
    @ObservedObject var windowDragSnap: WindowDragSnapMonitor
    @ObservedObject var shortcuts: ShortcutsRunner
    @ObservedObject var cleaningLock: KeyboardCleaningLock
    @ObservedObject var calendar: CalendarUpcomingController
    @ObservedObject var cameraMirror: CameraMirrorController
    @ObservedObject var cameraGuard: CameraGuardController
    @ObservedObject var quietHours: FocusQuietHoursController
    @ObservedObject var systemPulse: SystemPulseController
    @ObservedObject var keystrokeHUD: KeystrokeHUDController
    @ObservedObject var terminal: NotchTerminalController
    @ObservedObject var aiUsage: AIUsageTracker
    @ObservedObject var developerAPI: LocalDeveloperAPI
    @ObservedObject var menuBarSeparator: MenuBarSeparatorController
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    @ObservedObject var screenCapture: ScreenCaptureController
    @ObservedObject var meetingStudio: LiveMeetingStudioController

    @State private var activeSection: ToolSection? = nil
    @State private var searchText: String = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ActivityModel) {
        self.model = model
        self.localization = model.localization
        self.focusTimer = model.focusTimer
        self.scratchpad = model.scratchpad
        self.teleprompter = model.teleprompter
        self.reminders = model.reminders
        self.windowSnapper = model.windowSnapper
        self.windowDragSnap = model.windowDragSnap
        self.shortcuts = model.shortcuts
        self.cleaningLock = model.cleaningLock
        self.calendar = model.calendar
        self.cameraMirror = model.cameraMirror
        self.cameraGuard = model.cameraGuard
        self.quietHours = model.quietHours
        self.systemPulse = model.systemPulse
        self.keystrokeHUD = model.keystrokeHUD
        self.terminal = model.terminal
        self.aiUsage = model.aiUsage
        self.developerAPI = model.developerAPI
        self.menuBarSeparator = model.menuBarSeparator
        self.idleAnimation = model.idleAnimation
        self.screenCapture = model.screenCapture
        self.meetingStudio = model.meetingStudio
    }

    private var navSpring: Animation? {
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)
    }

    private func displayName(for section: ToolSection) -> String {
        localization.languageOverride == "system"
            ? section.title
            : localization.tr(section.localizationKey)
    }

    private func isLive(_ section: ToolSection) -> Bool {
        switch section {
        case .focus: focusTimer.isRunning
        case .prompter: teleprompter.isVisible
        case .lock: cleaningLock.isLocked
        case .mirror: cameraMirror.isOpen
        case .cameraGuard: cameraGuard.isEnabled && cameraGuard.isCameraInUse
        case .quiet: quietHours.manualQuietMode || quietHours.shouldSuppressAlert()
        case .keys: keystrokeHUD.isEnabled
        case .shell: terminal.isRunning
        case .api: developerAPI.isRunning
        default: false
        }
    }

    private func liveBadgeColor(for section: ToolSection) -> Color {
        switch section {
        case .lock: PremiumPalette.rose
        case .mirror, .shell, .api, .cameraGuard: PremiumPalette.sage
        case .focus, .quiet: PremiumPalette.amber
        default: PremiumPalette.slateBlue
        }
    }

    private func statusBadge(for section: ToolSection) -> (label: String, tint: Color) {
        switch section {
        case .focus:
            return focusTimer.isRunning ? ("Running", PremiumPalette.amber) : ("Ready", PremiumPalette.inkSecondary)
        case .notes:
            let count = scratchpad.notes.count
            return ("\(count) \(count == 1 ? "note" : "notes")", PremiumPalette.inkSecondary)
        case .prompter:
            return teleprompter.isVisible ? ("Live", PremiumPalette.slateBlue) : ("Standby", PremiumPalette.inkSecondary)
        case .remind:
            if !reminders.isEnabled { return ("Off", PremiumPalette.inkTertiary) }
            if reminders.accessState == .denied { return ("Denied", PremiumPalette.rose) }
            return (reminders.reminders.isEmpty ? "Clear" : "\(reminders.reminders.count) due", PremiumPalette.sage)
        case .capture:
            return screenCapture.isCapturing ? ("Capturing", PremiumPalette.amber) : ("Ready", PremiumPalette.inkSecondary)
        case .snap:
            let ax = AXIsProcessTrusted() && !windowSnapper.permissionDenied
            return ax ? ("Ready", PremiumPalette.sage) : ("AX Needed", PremiumPalette.amber)
        case .shortcuts:
            let count = shortcuts.pinnedShortcuts.count
            return count > 0 ? ("\(count) pinned", PremiumPalette.sage) : ("Ready", PremiumPalette.inkSecondary)
        case .lock:
            return cleaningLock.isLocked ? ("Locked", PremiumPalette.rose) : ("Ready", PremiumPalette.inkSecondary)
        case .calendar:
            if !calendar.isEnabled { return ("Off", PremiumPalette.inkTertiary) }
            if calendar.accessState == .denied { return ("Denied", PremiumPalette.rose) }
            return ("Live", PremiumPalette.sage)
        case .mirror:
            if cameraMirror.isOpen { return ("Live", PremiumPalette.sage) }
            return cameraMirror.permissionState == .denied ? ("Denied", PremiumPalette.rose) : ("Off", PremiumPalette.inkTertiary)
        case .cameraGuard:
            if !cameraGuard.isEnabled { return ("Off", PremiumPalette.inkTertiary) }
            return cameraGuard.isCameraInUse ? ("Active", PremiumPalette.sage) : ("Watching", PremiumPalette.amber)
        case .quiet:
            return quietHours.shouldSuppressAlert() ? ("Quiet", PremiumPalette.amber) : ("Normal", PremiumPalette.sage)
        case .pulse:
            return systemPulse.isMonitoring ? ("Live", PremiumPalette.slateBlue) : ("On Open", PremiumPalette.inkSecondary)
        case .keys:
            if keystrokeHUD.isSecureInputActive { return ("Paused", PremiumPalette.amber) }
            return keystrokeHUD.isEnabled ? ("Live", PremiumPalette.slateBlue) : ("Off", PremiumPalette.inkTertiary)
        case .shell:
            return terminal.isRunning ? ("Running", PremiumPalette.sage) : ("Stopped", PremiumPalette.inkTertiary)
        case .ai:
            return aiUsage.isRefreshing ? ("Scanning", PremiumPalette.amber) : ("Local", PremiumPalette.champagne)
        case .api:
            return developerAPI.isRunning ? ("Live", PremiumPalette.sage) : ("Off", PremiumPalette.inkTertiary)
        case .menubar:
            return menuBarSeparator.isEnabled ? (menuBarSeparator.iconsHidden ? "Hidden" : "Visible", PremiumPalette.sage) : ("Off", PremiumPalette.inkTertiary)
        case .idle:
            return (idleAnimation.spec.style.rawValue.capitalized, PremiumPalette.champagne)
        }
    }

    private func liveSubtitle(for section: ToolSection) -> String {
        switch section {
        case .focus:
            if focusTimer.isRunning {
                return focusTimer.mode == .stopwatch ? "Stopwatch live" : "\(focusTimer.mode.title) · live"
            }
            if focusTimer.mode == .stopwatch { return "Stopwatch" }
            let mins = max(1, Int((focusTimer.remainingSeconds / 60.0).rounded()))
            return "\(mins)m · Ready"
        case .notes:
            let count = scratchpad.notes.count
            return count == 0 ? "Quick capture" : "\(count) \(count == 1 ? "note" : "notes")"
        case .prompter:
            if teleprompter.isVisible { return teleprompter.isScrolling ? "Scrolling" : "Paused" }
            return "\(Int(teleprompter.speedWPM.rounded())) wpm"
        case .remind:
            if !reminders.isEnabled { return "Opt-in" }
            if reminders.accessState == .denied { return "Access denied" }
            let due = reminders.reminders.count
            return due == 0 ? "All clear" : "\(due) due"
        case .capture:
            return screenCapture.isCapturing ? "Capturing…" : "Clipboard + shelf"
        case .snap:
            return windowDragSnap.isEnabled ? "Drag enabled" : "6 zones"
        case .shortcuts:
            let pinned = shortcuts.pinnedShortcuts.count
            return pinned > 0 ? "\(pinned) pinned" : "Run workflows"
        case .lock:
            return cleaningLock.isLocked ? "Locked · \(cleaningLock.remainingSeconds)s" : "\(cleaningLock.defaultDuration)s lock"
        case .calendar:
            if !calendar.isEnabled { return "Opt-in" }
            if let next = calendar.nextEvent { return next.relativeLabel(now: Date()) }
            return calendar.accessState == .denied ? "Access denied" : "No events"
        case .mirror:
            return cameraMirror.isOpen ? "LED active" : "Pre-call check"
        case .cameraGuard:
            if !cameraGuard.isEnabled { return "Off" }
            return cameraGuard.isCameraInUse ? "Camera active" : "Monitoring"
        case .quiet:
            if quietHours.manualQuietMode { return "Muted" }
            return quietHours.schedule.isEnabled
                ? String(format: "%02d–%02d", quietHours.schedule.startHour, quietHours.schedule.endHour)
                : "Normal"
        case .pulse:
            if let latest = systemPulse.latest {
                return "CPU \(latest.cpuPercent)% · RAM \(latest.memoryPercent)%"
            }
            return "CPU · RAM · Net"
        case .keys:
            if keystrokeHUD.isSecureInputActive { return "Secure pause" }
            return keystrokeHUD.isEnabled ? "Active" : "Off"
        case .shell:
            return terminal.isRunning ? "Running" : URL(fileURLWithPath: terminal.currentShell).lastPathComponent
        case .ai:
            let observed = aiUsage.providers.reduce(0) { $0 + $1.totalObservedTokens }
            return observed > 0 ? compactTokens(observed) + " tok" : "Local logs"
        case .api:
            return developerAPI.isRunning ? "127.0.0.1:\(developerAPI.port)" : "Off"
        case .menubar:
            if !menuBarSeparator.isEnabled { return "Off" }
            return menuBarSeparator.iconsHidden ? "Icons hidden" : "Separator on"
        case .idle:
            return idleAnimation.spec.name
        }
    }

    private var activeSections: [ToolSection] {
        ToolSection.allCases.filter { isLive($0) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let active = activeSection {
                detailCanvas(for: active)
                    .id("detail-\(active.rawValue)")
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .trailing).combined(with: .opacity)
                            )
                    )
            } else {
                launchpadHub
                    .id("launchpad-hub")
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .move(edge: .leading).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)
                            )
                    )
            }
        }
        .clipped()
    }

    // MARK: - Studio Launchpad Hub

    private var launchpadHub: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return VStack(alignment: .leading, spacing: 10) {
            if meetingStudio.isInCall {
                liveMeetingBanner
            }

            // Compact recessed capsule search bar
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkTertiary)
                TextField("Search 19 studio tools…", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6.5)
            .background(
                Capsule(style: .continuous)
                    .fill(PremiumPalette.cardRecessed)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55)
                    )
            )

            // Active Now live strip (hidden completely when idle)
            if !activeSections.isEmpty && query.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ACTIVE NOW")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(PremiumPalette.inkTertiary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(activeSections) { section in
                                let dotColor = liveBadgeColor(for: section)
                                Button {
                                    model.haptics.perform(.alignment)
                                    withAnimation(navSpring) { activeSection = section }
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(dotColor)
                                            .frame(width: 5.5, height: 5.5)
                                        Text(displayName(for: section))
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                            .foregroundStyle(PremiumPalette.inkPrimary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(dotColor.opacity(0.14))
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(dotColor.opacity(0.32), lineWidth: 0.55)
                                            )
                                    )
                                    .contentShape(Capsule(style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                            }
                        }
                    }
                }
            }

            // Categorized 2-column Studio Launchpad tiles
            let columns = [
                GridItem(.flexible(), spacing: 7),
                GridItem(.flexible(), spacing: 7)
            ]

            let visibleGroups = ToolCategoryGroup.all.compactMap { group -> ToolCategoryGroup? in
                guard !query.isEmpty else { return group }
                let filtered = group.sections.filter { section in
                    section.title.lowercased().contains(query)
                        || displayName(for: section).lowercased().contains(query)
                        || liveSubtitle(for: section).lowercased().contains(query)
                        || group.title.lowercased().contains(query)
                }
                return filtered.isEmpty ? nil : ToolCategoryGroup(id: group.id, title: group.title, sections: filtered)
            }

            if visibleGroups.isEmpty {
                emptyPlaceholder(symbol: "magnifyingglass", text: "No tools match \"\(searchText)\".")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(visibleGroups) { group in
                            VStack(alignment: .leading, spacing: 5.5) {
                                Text(group.title)
                                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                    .tracking(0.8)
                                    .foregroundStyle(PremiumPalette.inkTertiary)
                                    .padding(.leading, 2)

                                LazyVGrid(columns: columns, spacing: 7) {
                                    ForEach(group.sections) { section in
                                        LaunchpadTile(
                                            section: section,
                                            title: displayName(for: section),
                                            subtitle: liveSubtitle(for: section),
                                            isLive: isLive(section),
                                            liveColor: liveBadgeColor(for: section)
                                        ) {
                                            model.haptics.perform(.alignment)
                                            withAnimation(navSpring) {
                                                activeSection = section
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxHeight: 280)
            }
        }
    }

    private var liveMeetingBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(PremiumPalette.sage.opacity(0.18))
                        .frame(width: 26, height: 26)
                    Image(systemName: meetingStudio.activeCallSymbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(PremiumPalette.sage)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(meetingStudio.activeCallAppName ?? "Call")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1.0)) { context in
                        Text("Live · \(meetingStudio.elapsedLabel(now: context.date))")
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PremiumPalette.sage)
                    }
                }
                Spacer(minLength: 4)
                statusPill(text: "ON CALL", tint: PremiumPalette.sage)
            }

            HStack(spacing: 5) {
                meetingActionPill(
                    title: model.meetingKit.isMicMuted ? "Unmute" : "Mute",
                    symbol: model.meetingKit.isMicMuted ? "mic.slash.fill" : "mic.fill",
                    tint: model.meetingKit.isMicMuted ? PremiumPalette.rose : PremiumPalette.pearl
                ) {
                    _ = model.meetingKit.toggleMicMute()
                }
                meetingActionPill(
                    title: "Mirror",
                    symbol: "video.fill",
                    tint: cameraMirror.isOpen ? PremiumPalette.sage : PremiumPalette.pearl
                ) {
                    let opening = !cameraMirror.isOpen
                    cameraMirror.toggle()
                    if opening { model.onDismissActiveHost?() }
                }
                meetingActionPill(
                    title: "Prompter",
                    symbol: "text.alignleft",
                    tint: teleprompter.isVisible ? PremiumPalette.slateBlue : PremiumPalette.pearl
                ) {
                    let opening = !teleprompter.isVisible
                    teleprompter.toggleVisibility()
                    if opening { model.onDismissActiveHost?() }
                }
                if let next = calendar.nextEvent, next.meetingURL != nil {
                    meetingActionPill(
                        title: "Join Next",
                        symbol: "arrow.up.right",
                        tint: PremiumPalette.sage
                    ) {
                        calendar.join(next)
                    }
                }
            }
        }
        .padding(10)
        .background { ObsidianCardSurface(tint: PremiumPalette.sage, elevated: true, cornerRadius: 16) }
    }

    private func meetingActionPill(title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                Image(systemName: symbol)
                    .font(.system(size: 8.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                Capsule(style: .continuous)
                    .fill(PremiumPalette.cardRecessed)
                    .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    // MARK: - Dedicated Tool Detail Canvas

    private func detailCanvas(for section: ToolSection) -> some View {
        let badge = statusBadge(for: section)

        return VStack(alignment: .leading, spacing: 11) {
            // Luxury single-row navigation header
            HStack(spacing: 8) {
                Button {
                    model.haptics.perform(.alignment)
                    withAnimation(navSpring) { activeSection = nil }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .bold))
                        Text(localization.tr("Tools"))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PremiumPalette.cardRecessed)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55)
                            )
                    )
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("Back to Tools")

                HStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(section.accent.opacity(0.16))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(section.accent.opacity(0.30), lineWidth: 0.5)
                            )
                        Image(systemName: section.symbol)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(section.accent)
                    }
                    .frame(width: 22, height: 22)

                    Text(displayName(for: section))
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 4)

                statusPill(text: badge.label, tint: badge.tint)
            }

            // Tool canvas content
            Group {
                switch section {
                case .focus:
                    FocusToolPane(focus: focusTimer)
                case .notes:
                    NotesToolPane(scratchpad: scratchpad, tray: model.tray)
                case .prompter:
                    PrompterToolPane(teleprompter: teleprompter) {
                        model.onDismissActiveHost?()
                    }
                case .remind:
                    RemindersToolPane(reminders: reminders)
                case .capture:
                    ScreenCaptureToolPane(screenCapture: screenCapture, tray: model.tray)
                case .snap:
                    SnapToolPane(windowSnapper: windowSnapper, windowDragSnap: windowDragSnap)
                case .shortcuts:
                    ShortcutsToolPane(shortcuts: shortcuts)
                case .lock:
                    CleaningLockToolPane(lock: cleaningLock)
                case .calendar:
                    CalendarToolPane(calendar: calendar)
                case .mirror:
                    MirrorToolPane(cameraMirror: cameraMirror) {
                        model.onDismissActiveHost?()
                    }
                case .cameraGuard:
                    CameraGuardToolPane(cameraGuard: cameraGuard)
                case .quiet:
                    QuietHoursToolPane(quietHours: quietHours)
                case .pulse:
                    SystemPulseToolPane(systemPulse: systemPulse)
                case .keys:
                    KeystrokeHUDToolPane(keystrokeHUD: keystrokeHUD)
                case .shell:
                    TerminalToolPane(terminal: terminal)
                case .ai:
                    AIToolPane(aiUsage: aiUsage)
                case .api:
                    DevAPIToolPane(developerAPI: developerAPI)
                case .menubar:
                    MenuBarHideToolPane(menuBarSeparator: menuBarSeparator)
                case .idle:
                    IdleAnimToolPane(idleAnimation: idleAnimation)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct LaunchpadTile: View {
    let section: ToolSection
    let title: String
    let subtitle: String
    let isLive: Bool
    let liveColor: Color
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8.5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(section.accent.opacity(isHovered ? 0.22 : 0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(section.accent.opacity(isHovered ? 0.42 : 0.24), lineWidth: 0.55)
                        )
                    Image(systemName: section.symbol)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(section.accent)
                }
                .frame(width: 30, height: 30)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 4) {
                        Text(title)
                            .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        if isLive {
                            Circle()
                                .fill(liveColor)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                    Text(subtitle)
                        .font(.system(size: 9.2, weight: .medium, design: .rounded))
                        .foregroundStyle(isLive ? liveColor.opacity(0.92) : PremiumPalette.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ObsidianCardSurface(
                    tint: isLive ? liveColor : (isHovered ? section.accent : nil),
                    elevated: isHovered || isLive,
                    cornerRadius: 13
                )
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78), value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}
