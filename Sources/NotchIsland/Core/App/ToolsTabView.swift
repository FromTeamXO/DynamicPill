import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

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
                    cameraMirror.toggle()
                }
                meetingActionPill(
                    title: "Prompter",
                    symbol: "text.alignleft",
                    tint: teleprompter.isVisible ? PremiumPalette.slateBlue : PremiumPalette.pearl
                ) {
                    teleprompter.toggleVisibility()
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
                    PrompterToolPane(teleprompter: teleprompter)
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
                    MirrorToolPane(cameraMirror: cameraMirror)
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

// MARK: - 1. Focus Studio

private struct FocusToolPane: View {
    @ObservedObject var focus: FocusTimerController
    @State private var customMinutes: Int = 25

    var body: some View {
        VStack(spacing: 10) {
            // Hero circular timer dial
            VStack(spacing: 10) {
                if focus.isRunning {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        timerDial(at: context.date)
                    }
                } else {
                    timerDial(at: Date())
                }

                // Primary pearl button + recessed Reset / Skip-or-Lap circles
                HStack(spacing: 10) {
                    IconCircleButton(symbol: "arrow.counterclockwise", tint: PremiumPalette.inkSecondary, size: 32, help: "Reset") {
                        focus.reset()
                    }

                    Button {
                        focus.togglePlayPause()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: focus.isRunning ? "pause.fill" : "play.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(focus.isRunning ? "Pause" : "Start")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(PremiumPalette.obsidianBottom)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 8)
                        .background(Capsule(style: .continuous).fill(PremiumPalette.pearl))
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()

                    if focus.mode == .stopwatch {
                        IconCircleButton(symbol: "flag.fill", tint: PremiumPalette.slateBlue, size: 32, help: "Lap") {
                            focus.recordLap()
                        }
                    } else {
                        IconCircleButton(symbol: "forward.end.fill", tint: PremiumPalette.amber, size: 32, help: "Skip") {
                            focus.skipToNextPhase()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 10)
            .background { ObsidianCardSurface(tint: presetTint(focus.mode), cornerRadius: 16) }

            // Preset selector pills
            HStack(spacing: 4) {
                ForEach(FocusPreset.all) { preset in
                    let isActive = focus.mode == preset.mode && focus.targetDurationSeconds == preset.minutes * 60
                    ToolPillButton(title: "\(preset.minutes)m", tint: presetTint(preset.mode), isActive: isActive) {
                        customMinutes = preset.minutes
                        focus.startPreset(preset)
                    }
                }
                ToolPillButton(title: "SW", tint: PremiumPalette.slateBlue, isActive: focus.mode == .stopwatch) {
                    focus.startStopwatch()
                }
            }

            // Custom minutes row
            HStack(spacing: 6) {
                Text("CUSTOM DURATION")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer(minLength: 4)
                StepperButton(symbol: "minus") {
                    customMinutes = max(FocusTimerController.customMinuteRange.lowerBound, customMinutes - 5)
                }
                Text("\(customMinutes)m")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(minWidth: 32)
                StepperButton(symbol: "plus") {
                    customMinutes = min(FocusTimerController.customMinuteRange.upperBound, customMinutes + 5)
                }
                ToolPillButton(title: "Set", tint: PremiumPalette.amber, isActive: false) {
                    focus.startCustom(minutes: customMinutes, mode: .focus)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            // Laps OR 7-day capsule chart
            if focus.mode == .stopwatch && !focus.laps.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("LAP SPLITS")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(Array(focus.laps.enumerated().reversed()), id: \.offset) { idx, lap in
                                HStack {
                                    Text("Lap \(idx + 1)")
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(PremiumPalette.inkSecondary)
                                    Spacer()
                                    Text(formatClock(lap))
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(PremiumPalette.inkPrimary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.03)))
                            }
                        }
                    }
                    .frame(maxHeight: 68)
                }
                .padding(10)
                .background { ObsidianCardSurface(cornerRadius: 14) }
            } else {
                sevenDayStatsCard
            }
        }
    }

    private func timerDial(at date: Date) -> some View {
        let isCountdown = focus.mode.isCountdown
        let seconds = isCountdown
            ? focus.displayedRemainingSeconds(at: date)
            : focus.displayedStopwatchElapsed(at: date)
        let progress: Double = isCountdown && focus.targetDurationSeconds > 0
            ? min(1.0, max(0.0, 1.0 - seconds / Double(focus.targetDurationSeconds)))
            : (focus.isRunning ? 0.55 : 0.0)
        let tint = presetTint(focus.mode)

        return ZStack {
            Circle()
                .fill(PremiumPalette.obsidianBottom.opacity(0.55))
            Circle()
                .stroke(Color.white.opacity(0.09), lineWidth: 5)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(
                    LinearGradient(
                        colors: [tint.opacity(0.85), tint],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: 2) {
                Text(focus.mode.title.uppercased())
                    .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                    .tracking(0.85)
                    .foregroundStyle(tint.opacity(0.92))
                Text(formatClock(seconds))
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)
            }
        }
        .frame(width: 112, height: 112)
    }

    private var sevenDayStatsCard: some View {
        let buckets = focus.sevenDayBuckets()
        let maxMinutes = max(1, buckets.map(\.minutes).max() ?? 1)

        return VStack(spacing: 8) {
            HStack(spacing: 7) {
                statTile(symbol: "flame.fill", title: "STREAK", value: "\(focus.currentStreakDays)d", tint: PremiumPalette.amber)
                statTile(symbol: "clock.fill", title: "TODAY", value: "\(focus.todayFocusMinutes)m", tint: PremiumPalette.sage)
            }

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                    let isToday = index == buckets.count - 1
                    let fraction = CGFloat(bucket.minutes) / CGFloat(maxMinutes)
                    VStack(spacing: 3.5) {
                        Capsule(style: .continuous)
                            .fill(
                                bucket.minutes > 0
                                    ? (isToday ? PremiumPalette.sage : PremiumPalette.sage.opacity(0.55))
                                    : Color.white.opacity(0.08)
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: max(5, 30 * fraction))
                        Text(bucket.label)
                            .font(.system(size: 8.5, weight: isToday ? .semibold : .medium, design: .rounded))
                            .foregroundStyle(isToday ? PremiumPalette.inkPrimary : PremiumPalette.inkTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(height: 44, alignment: .bottom)
        }
        .padding(10)
        .background { ObsidianCardSurface(cornerRadius: 14) }
    }

    private func statTile(symbol: String, title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 0.5) {
                Text(title)
                    .font(.system(size: 7.8, weight: .semibold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Text(value)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.035)))
    }

    private func presetTint(_ mode: FocusMode) -> Color {
        switch mode {
        case .focus: PremiumPalette.amber
        case .shortBreak: PremiumPalette.sage
        case .longBreak: PremiumPalette.slateBlue
        case .stopwatch: PremiumPalette.pearl
        }
    }

    private func formatClock(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

// MARK: - 2. Scratchpad

private struct NotesToolPane: View {
    @ObservedObject var scratchpad: ScratchpadStore
    let tray: DropTrayManager
    @State private var copiedFeedback = false
    @State private var sentFeedback = false

    var body: some View {
        let activeNote = scratchpad.selectedNote ?? scratchpad.sortedNotes.first

        VStack(spacing: 9) {
            HStack(spacing: 5) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4.5) {
                        ForEach(scratchpad.sortedNotes) { note in
                            let isSelected = activeNote?.id == note.id
                            Button {
                                scratchpad.selectedNoteID = note.id
                            } label: {
                                HStack(spacing: 3.5) {
                                    if note.isPinned {
                                        Image(systemName: "pin.fill")
                                            .font(.system(size: 7.5))
                                            .foregroundStyle(PremiumPalette.amber)
                                    }
                                    Text(note.title.isEmpty ? "Untitled" : note.title)
                                        .font(.system(size: 10, weight: isSelected ? .semibold : .medium, design: .rounded))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? PremiumPalette.cardElevated : PremiumPalette.cardRecessed)
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(isSelected ? Color.white.opacity(0.22) : PremiumPalette.cardStroke, lineWidth: 0.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                    }
                }
                IconCircleButton(symbol: "plus", tint: PremiumPalette.pearl, size: 24, help: "New Note") {
                    _ = scratchpad.createNote(title: "Note \(scratchpad.notes.count + 1)", body: "")
                }
                if let activeNote {
                    IconCircleButton(symbol: "trash", tint: PremiumPalette.rose, size: 24, help: "Delete Note") {
                        scratchpad.deleteNote(id: activeNote.id)
                    }
                }
            }

            if let note = activeNote {
                VStack(spacing: 7) {
                    TextField(
                        "Title",
                        text: Binding(
                            get: { note.title },
                            set: { scratchpad.updateNote(id: note.id, title: $0) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)

                    Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.55)

                    TextEditor(
                        text: Binding(
                            get: { note.body },
                            set: { scratchpad.updateNote(id: note.id, body: $0) }
                        )
                    )
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 11.5, design: note.isMonospace ? .monospaced : .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(height: 118)
                }
                .padding(11)
                .background { ObsidianCardSurface(elevated: true, cornerRadius: 14) }

                HStack(spacing: 5) {
                    Text("\(ScratchpadStore.wordCount(note.body))w · \(ScratchpadStore.charCount(note.body))c")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkTertiary)

                    Spacer(minLength: 2)

                    IconCircleButton(
                        symbol: note.isPinned ? "pin.fill" : "pin",
                        tint: note.isPinned ? PremiumPalette.amber : PremiumPalette.inkSecondary,
                        size: 24,
                        help: note.isPinned ? "Unpin Note" : "Pin Note"
                    ) {
                        scratchpad.togglePin(id: note.id)
                    }
                    IconCircleButton(
                        symbol: "chevron.left.forwardslash.chevron.right",
                        tint: note.isMonospace ? PremiumPalette.slateBlue : PremiumPalette.inkSecondary,
                        size: 24,
                        help: "Toggle Monospace"
                    ) {
                        scratchpad.toggleMonospace(id: note.id)
                    }
                    IconCircleButton(
                        symbol: copiedFeedback ? "checkmark" : "doc.on.doc",
                        tint: copiedFeedback ? PremiumPalette.sage : PremiumPalette.inkSecondary,
                        size: 24,
                        help: "Copy Note"
                    ) {
                        if scratchpad.copyToClipboard(id: note.id) {
                            copiedFeedback = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.2))
                                copiedFeedback = false
                            }
                        }
                    }

                    Button {
                        if scratchpad.sendToFileTray(id: note.id, tray: tray) != nil {
                            sentFeedback = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(1.4))
                                sentFeedback = false
                            }
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: sentFeedback ? "checkmark" : "tray.and.arrow.down")
                                .font(.system(size: 9, weight: .semibold))
                            Text(sentFeedback ? "Sent" : "Shelf")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(sentFeedback ? PremiumPalette.obsidianBottom : PremiumPalette.pearl)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(sentFeedback ? PremiumPalette.sage : PremiumPalette.cardElevated)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(sentFeedback ? PremiumPalette.sage : PremiumPalette.cardStroke, lineWidth: 0.5)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            } else {
                emptyPlaceholder(symbol: "note.text", text: "No notes yet. Tap + to capture a quick thought.")
            }
        }
    }
}

// MARK: - 3. Teleprompter

private struct PrompterToolPane: View {
    @ObservedObject var teleprompter: TeleprompterController

    var body: some View {
        let activeScript = teleprompter.selectedScript ?? teleprompter.scripts.first

        VStack(spacing: 9) {
            HStack(spacing: 5) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4.5) {
                        ForEach(teleprompter.scripts) { script in
                            let isSelected = activeScript?.id == script.id
                            Button {
                                teleprompter.selectedScriptID = script.id
                            } label: {
                                Text(script.title.isEmpty ? "Untitled" : script.title)
                                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium, design: .rounded))
                                    .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(isSelected ? PremiumPalette.cardElevated : PremiumPalette.cardRecessed)
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(isSelected ? Color.white.opacity(0.22) : PremiumPalette.cardStroke, lineWidth: 0.5)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                    }
                }
                IconCircleButton(symbol: "plus", tint: PremiumPalette.pearl, size: 24, help: "New Script") {
                    _ = teleprompter.addScript(title: "Script \(teleprompter.scripts.count + 1)", body: "")
                }
                if let activeScript {
                    IconCircleButton(symbol: "trash", tint: PremiumPalette.rose, size: 24, help: "Delete Script") {
                        teleprompter.deleteScript(id: activeScript.id)
                    }
                }
            }

            if let script = activeScript {
                VStack(spacing: 7) {
                    TextField(
                        "Script Title",
                        text: Binding(
                            get: { script.title },
                            set: { teleprompter.updateScript(id: script.id, title: $0, body: script.body) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)

                    Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.55)

                    TextEditor(
                        text: Binding(
                            get: { script.body },
                            set: { teleprompter.updateScript(id: script.id, title: script.title, body: $0) }
                        )
                    )
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 11.2, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(height: 90)
                }
                .padding(10)
                .background { ObsidianCardSurface(elevated: true, cornerRadius: 14) }
            } else {
                emptyPlaceholder(symbol: "text.alignleft", text: "No scripts yet. Tap + to create one.")
            }

            // Parameter dial row
            HStack(spacing: 6) {
                parameterStepper(
                    label: "WPM",
                    value: "\(Int(teleprompter.speedWPM.rounded()))",
                    onMinus: { teleprompter.adjustSpeed(by: -15) },
                    onPlus: { teleprompter.adjustSpeed(by: 15) }
                )
                parameterStepper(
                    label: "SIZE",
                    value: "\(Int(teleprompter.fontSize.rounded()))pt",
                    onMinus: { teleprompter.fontSize -= 1 },
                    onPlus: { teleprompter.fontSize += 1 }
                )
                Button {
                    teleprompter.stealthFromScreenShare.toggle()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: teleprompter.stealthFromScreenShare ? "eye.slash.fill" : "eye")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(teleprompter.stealthFromScreenShare ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                        Text("Stealth")
                            .font(.system(size: 8, weight: .semibold, design: .rounded))
                            .foregroundStyle(teleprompter.stealthFromScreenShare ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                    }
                    .frame(width: 48, height: 38)
                    .background {
                        ObsidianCardSurface(
                            tint: teleprompter.stealthFromScreenShare ? PremiumPalette.sage : nil,
                            cornerRadius: 11
                        )
                    }
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Hide Teleprompter from Screen Share")
            }

            HStack(spacing: 6) {
                ToolActionButton(
                    title: teleprompter.isVisible ? "Hide Teleprompter" : "Open Teleprompter",
                    symbol: teleprompter.isVisible ? "xmark.circle" : "rectangle.topthird.inset.filled",
                    tint: teleprompter.isVisible ? PremiumPalette.slateBlue : PremiumPalette.pearl,
                    isProminent: true
                ) {
                    teleprompter.toggleVisibility()
                }

                if teleprompter.isVisible {
                    ToolActionButton(
                        title: teleprompter.isScrolling ? "Pause" : "Play",
                        symbol: teleprompter.isScrolling ? "pause.fill" : "play.fill",
                        tint: PremiumPalette.amber
                    ) {
                        teleprompter.toggleScroll()
                    }
                    IconCircleButton(symbol: "arrow.counterclockwise", tint: PremiumPalette.inkSecondary, size: 30, help: "Reset Position") {
                        teleprompter.resetPosition()
                    }
                }
            }
        }
    }

    private func parameterStepper(label: String, value: String, onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        VStack(spacing: 3) {
            Text(label)
                .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(PremiumPalette.inkTertiary)
            HStack(spacing: 4) {
                StepperButton(symbol: "minus", action: onMinus)
                Text(value)
                    .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(minWidth: 28)
                StepperButton(symbol: "plus", action: onPlus)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background { ObsidianCardSurface(cornerRadius: 11) }
    }
}

// MARK: - 4. Reminders

private struct RemindersToolPane: View {
    @ObservedObject var reminders: RemindersController
    @State private var draftTitle = ""

    var body: some View {
        let now = Date()

        VStack(alignment: .leading, spacing: 9) {
            if !reminders.isEnabled {
                onboardingCard(
                    symbol: "checklist",
                    tint: PremiumPalette.sage,
                    title: "Apple Reminders",
                    detail: "Capture tasks and review items due within 7 days right from the notch.",
                    actionTitle: "Enable Reminders"
                ) {
                    reminders.setEnabled(true)
                }
            } else {
                HStack(spacing: 6) {
                    Toggle(
                        "Reminders Enabled",
                        isOn: Binding(get: { reminders.isEnabled }, set: { reminders.setEnabled($0) })
                    )
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    IconCircleButton(symbol: "arrow.clockwise", tint: PremiumPalette.inkSecondary, size: 24, help: "Refresh Reminders") {
                        reminders.refresh()
                    }
                }

                if reminders.accessState == .denied {
                    ToolActionButton(title: "Open Reminders Settings", symbol: "gearshape.fill", tint: PremiumPalette.amber) {
                        reminders.openRemindersSettings()
                    }
                } else if reminders.accessState == .authorized {
                    HStack(spacing: 6) {
                        TextField("Quick add reminder…", text: $draftTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkPrimary)
                            .onSubmit(submitDraft)

                        Button(action: submitDraft) {
                            Text("+ Add")
                                .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                                .foregroundStyle(PremiumPalette.obsidianBottom)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .background(Capsule(style: .continuous).fill(PremiumPalette.pearl))
                        }
                        .buttonStyle(.plain)
                        .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .focusEffectDisabled()
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 5)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PremiumPalette.cardRecessed)
                            .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                    )

                    if let error = reminders.lastError, !error.isEmpty {
                        errorCaption(error)
                    }

                    if reminders.reminders.isEmpty {
                        emptyPlaceholder(symbol: "checkmark.circle", text: "No reminders due in the next 7 days.")
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 5) {
                                ForEach(reminders.reminders) { item in
                                    HStack(spacing: 8) {
                                        Button {
                                            Task { await reminders.toggleComplete(id: item.id) }
                                        } label: {
                                            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(item.isCompleted ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                                        }
                                        .buttonStyle(.plain)
                                        .focusEffectDisabled()

                                        Text(item.title)
                                            .font(.system(size: 11, weight: .medium, design: .rounded))
                                            .foregroundStyle(item.isCompleted ? PremiumPalette.inkTertiary : PremiumPalette.inkPrimary)
                                            .strikethrough(item.isCompleted)
                                            .lineLimit(1)

                                        Spacer(minLength: 4)

                                        if let due = item.dueLabel(now: now) {
                                            let dueTint: Color = due == "Overdue" ? PremiumPalette.rose : (due == "Today" ? PremiumPalette.amber : PremiumPalette.slateBlue)
                                            statusPill(text: due, tint: dueTint)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background { ObsidianCardSurface(cornerRadius: 11) }
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }
                }
            }
        }
    }

    private func submitDraft() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draftTitle = ""
        Task { _ = await reminders.addReminder(title: trimmed) }
    }
}

// MARK: - 5. Screen Capture

private struct ScreenCaptureToolPane: View {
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

private struct SnapToolPane: View {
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

private struct ShortcutsToolPane: View {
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

private struct CleaningLockToolPane: View {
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

// MARK: - 9. Calendar Up Next

private struct CalendarToolPane: View {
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

private struct MirrorToolPane: View {
    @ObservedObject var cameraMirror: CameraMirrorController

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
                cameraMirror.toggle()
            }
        }
    }
}

// MARK: - 11. Camera Guard

private struct CameraGuardToolPane: View {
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

private struct QuietHoursToolPane: View {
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

// MARK: - 13. System Pulse Telemetry

private struct SystemPulseToolPane: View {
    @ObservedObject var systemPulse: SystemPulseController

    var body: some View {
        let latest = systemPulse.latest

        VStack(alignment: .leading, spacing: 9) {
            // Dual hero stat tiles
            HStack(spacing: 7) {
                heroMetricTile(title: "CPU LOAD", value: latest.map { "\($0.cpuPercent)%" } ?? "—", tint: PremiumPalette.slateBlue, fraction: Double(latest?.cpuPercent ?? 0) / 100.0)
                heroMetricTile(title: "MEMORY", value: latest.map { "\($0.memoryPercent)%" } ?? "—", tint: PremiumPalette.sage, fraction: Double(latest?.memoryPercent ?? 0) / 100.0)
            }

            // Lush multi-line Canvas sparkline with subtle baseline gradient fill (zero .mask/.blur)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    legendDot(color: PremiumPalette.slateBlue, label: "CPU")
                    legendDot(color: PremiumPalette.sage, label: "RAM")
                    Spacer()
                    Text("0% idle when closed")
                        .font(.system(size: 8.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }

                Canvas { context, size in
                    let samples = systemPulse.samples
                    guard samples.count >= 2 else { return }
                    let cpuValues = samples.map { Double($0.cpuPercent) }
                    let ramValues = samples.map { Double($0.memoryPercent) }

                    // Subtle horizontal gridlines
                    for yFrac in [0.25, 0.5, 0.75] {
                        var grid = Path()
                        let y = size.height * CGFloat(yFrac)
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: size.width, y: y))
                        context.stroke(grid, with: .color(Color.white.opacity(0.055)), lineWidth: 0.6)
                    }

                    let cpuFill = sparklineFillPath(values: cpuValues, in: size)
                    context.fill(
                        cpuFill,
                        with: .linearGradient(
                            Gradient(colors: [PremiumPalette.slateBlue.opacity(0.24), .clear]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )

                    let ramLine = sparklinePath(values: ramValues, in: size)
                    let cpuLine = sparklinePath(values: cpuValues, in: size)
                    context.stroke(ramLine, with: .color(PremiumPalette.sage.opacity(0.82)), lineWidth: 1.45)
                    context.stroke(cpuLine, with: .color(PremiumPalette.slateBlue), lineWidth: 1.8)
                }
                .frame(height: 68)
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 14) }

            // Throughput cards
            HStack(spacing: 7) {
                throughputTile(symbol: "arrow.down", title: "DOWNLOAD", value: SystemPulseController.formatThroughput(bytesPerSec: latest?.rxBytesPerSec ?? 0), tint: PremiumPalette.sage)
                throughputTile(symbol: "arrow.up", title: "UPLOAD", value: SystemPulseController.formatThroughput(bytesPerSec: latest?.txBytesPerSec ?? 0), tint: PremiumPalette.amber)
            }
        }
        .onAppear { systemPulse.startMonitoring() }
        .onDisappear { systemPulse.stop() }
    }

    private func heroMetricTile(title: String, value: String, tint: Color, fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                .tracking(0.65)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PremiumPalette.inkPrimary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous).fill(Color.white.opacity(0.08))
                    Capsule(style: .continuous)
                        .fill(tint)
                        .frame(width: fraction <= 0 ? 0 : max(4, geo.size.width * CGFloat(min(1, fraction))))
                }
            }
            .frame(height: 3.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background { ObsidianCardSurface(tint: tint, cornerRadius: 14) }
    }

    private func throughputTile(symbol: String, title: String, value: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Text(value)
                    .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background { ObsidianCardSurface(cornerRadius: 12) }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5.5, height: 5.5)
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
        }
    }

    private func sparklinePath(values: [Double], in size: CGSize) -> Path {
        var path = Path()
        guard values.count >= 2 else { return path }
        let stepX = size.width / CGFloat(values.count - 1)
        for (i, raw) in values.enumerated() {
            let y = size.height - CGFloat(min(100, max(0, raw)) / 100.0) * size.height
            let pt = CGPoint(x: CGFloat(i) * stepX, y: y)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }

    private func sparklineFillPath(values: [Double], in size: CGSize) -> Path {
        var path = sparklinePath(values: values, in: size)
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: size.height))
        path.closeSubpath()
        return path
    }
}

// MARK: - 14. Keystroke HUD

private struct KeystrokeHUDToolPane: View {
    @ObservedObject var keystrokeHUD: KeystrokeHUDController

    var body: some View {
        let needsPermission = keystrokeHUD.permissionDenied || !AXIsProcessTrusted()

        VStack(alignment: .leading, spacing: 9) {
            // Machined keycap preview strip
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    KeycapView(label: "⌘", large: true)
                    KeycapView(label: "⇧", large: true)
                    KeycapView(label: "K", large: true)
                }
                Text("Floating click-through keycaps for demos & screencasts.")
                    .font(.system(size: 9.5, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 10)
            .background { ObsidianCardSurface(cornerRadius: 14) }

            VStack(spacing: 7) {
                Toggle(
                    "Enable Keystroke HUD",
                    isOn: Binding(get: { keystrokeHUD.isEnabled }, set: { keystrokeHUD.setEnabled($0) })
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.5)

                Toggle("Show plain characters", isOn: $keystrokeHUD.showPlainCharacters)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 10.2, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 13) }

            HStack(spacing: 7) {
                Image(systemName: keystrokeHUD.isSecureInputActive ? "lock.fill" : "checkmark.shield.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(keystrokeHUD.isSecureInputActive ? PremiumPalette.amber : PremiumPalette.sage)
                Text(
                    keystrokeHUD.isSecureInputActive
                        ? "Secure Input Active — keycaps paused"
                        : "Auto-pauses inside password fields & sudo"
                )
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7.5)
            .background { ObsidianCardSurface(tint: keystrokeHUD.isSecureInputActive ? PremiumPalette.amber : nil, cornerRadius: 11) }

            if needsPermission {
                ToolActionButton(title: "Open Accessibility Settings", symbol: "gearshape.fill", tint: PremiumPalette.amber) {
                    keystrokeHUD.openAccessibilitySettings()
                }
            }
        }
    }
}

// MARK: - 15. Terminal PTY Console

private struct TerminalToolPane: View {
    @ObservedObject var terminal: NotchTerminalController
    @State private var commandText = ""

    var body: some View {
        let shellName = URL(fileURLWithPath: terminal.currentShell).lastPathComponent

        VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 0) {
                // Console chrome header
                HStack(spacing: 6) {
                    Circle()
                        .fill(terminal.isRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                        .frame(width: 7, height: 7)
                    Text(shellName)
                        .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    if terminal.isRunning {
                        microButton("Ctrl-C", tint: PremiumPalette.amber) { terminal.sendInterrupt() }
                        microButton("Clear", tint: PremiumPalette.inkSecondary) { terminal.clearOutput() }
                        microButton("Stop", tint: PremiumPalette.rose) { terminal.stop() }
                    } else {
                        microButton("Start", tint: PremiumPalette.sage) { terminal.start() }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.035))

                Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.5)

                // Dark Obsidian PTY output surface
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(terminal.outputText.isEmpty ? (terminal.isRunning ? "Session ready…" : "Tap Start to spawn an interactive PTY shell.") : terminal.outputText)
                                .font(.system(size: 9.8, design: .monospaced))
                                .foregroundStyle(terminal.outputText.isEmpty ? PremiumPalette.inkTertiary : PremiumPalette.inkPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                            Color.clear.frame(height: 1).id("terminal-end")
                        }
                        .padding(9)
                    }
                    .frame(height: 126)
                    .onChange(of: terminal.outputText) { _, _ in
                        proxy.scrollTo("terminal-end", anchor: .bottom)
                    }
                }

                Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.5)

                // Inline prompt
                HStack(spacing: 6) {
                    Text("$")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(terminal.isRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                    TextField("Run command…", text: $commandText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .disabled(!terminal.isRunning)
                        .onSubmit {
                            let cmd = commandText
                            commandText = ""
                            terminal.sendCommand(cmd)
                        }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color(red: 0.020, green: 0.024, blue: 0.031))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.6)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

            if let error = terminal.lastError, !error.isEmpty {
                errorCaption(error)
            }
        }
    }

    private func microButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(tint.opacity(0.14))
                        .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.30), lineWidth: 0.5))
                )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

// MARK: - 16. AI Usage

private struct AIToolPane: View {
    @ObservedObject var aiUsage: AIUsageTracker
    @State private var showForm = false
    @State private var editingConfigID: UUID? = nil
    @State private var draftName = ""
    @State private var draftSymbol = "cpu.fill"
    @State private var draftFolderPath = ""
    @State private var draftInputTokens = ""
    @State private var draftOutputTokens = ""
    @State private var draftNote = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("ON-DEVICE LOG TELEMETRY")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .tracking(0.7)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer(minLength: 4)
                Button {
                    if showForm && editingConfigID == nil {
                        resetForm()
                    } else {
                        editingConfigID = nil
                        draftName = ""
                        draftSymbol = "cpu.fill"
                        draftFolderPath = ""
                        draftInputTokens = ""
                        draftOutputTokens = ""
                        draftNote = ""
                        showForm = true
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: showForm ? "xmark" : "plus")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(showForm ? "Close" : "Add")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PremiumPalette.cardRecessed)
                            .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                    )
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()

                Button {
                    Task { await aiUsage.refresh() }
                } label: {
                    HStack(spacing: 4) {
                        if aiUsage.isRefreshing {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        Text("Scan Logs")
                            .font(.system(size: 9.8, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(PremiumPalette.obsidianBottom)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(PremiumPalette.pearl))
                }
                .buttonStyle(.plain)
                .disabled(aiUsage.isRefreshing)
                .focusEffectDisabled()
            }

            if showForm {
                customProviderForm
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    ForEach(aiUsage.providers) { provider in
                        providerCard(provider)
                    }
                }
            }
            .frame(maxHeight: showForm ? 160 : 260)
        }
    }

    private var customProviderForm: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(editingConfigID == nil ? "ADD CUSTOM PROVIDER" : "EDIT CUSTOM PROVIDER")
                .font(.system(size: 8, weight: .semibold, design: .rounded))
                .tracking(0.65)
                .foregroundStyle(PremiumPalette.inkTertiary)

            TextField("e.g. Gemini CLI, Ollama, Windsurf", text: $draftName)
                .textFieldStyle(.plain)
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))

            // Compact SF Symbol icon picker
            HStack(spacing: 4) {
                ForEach(AIUsageTracker.allowedCustomSymbols, id: \.self) { symbol in
                    let isSelected = draftSymbol == symbol
                    Button {
                        draftSymbol = symbol
                    } label: {
                        Image(systemName: symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isSelected ? PremiumPalette.obsidianBottom : PremiumPalette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? PremiumPalette.pearl : Color.white.opacity(0.04))
                            )
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            HStack(spacing: 5) {
                TextField("Optional log folder path (~/.tool/logs)", text: $draftFolderPath)
                    .textFieldStyle(.plain)
                    .font(.system(size: 9.8, design: .monospaced))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))

                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.allowsMultipleSelection = false
                    if panel.runModal() == .OK, let url = panel.url {
                        draftFolderPath = url.path
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.pearl)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(PremiumPalette.cardElevated)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                )
                .focusEffectDisabled()
            }

            HStack(spacing: 5) {
                TextField("Manual In", text: $draftInputTokens)
                    .textFieldStyle(.plain)
                    .font(.system(size: 9.8, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))
                TextField("Manual Out", text: $draftOutputTokens)
                    .textFieldStyle(.plain)
                    .font(.system(size: 9.8, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))
            }

            TextField("Optional note", text: $draftNote)
                .textFieldStyle(.plain)
                .font(.system(size: 9.8, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.045)))

            HStack(spacing: 6) {
                Button {
                    saveCustomProvider()
                } label: {
                    Text("Save")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.obsidianBottom)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5.5)
                        .background(Capsule(style: .continuous).fill(PremiumPalette.pearl))
                }
                .buttonStyle(.plain)
                .disabled(AIUsageTracker.sanitizedCustomName(draftName) == nil)
                .focusEffectDisabled()

                Button {
                    resetForm()
                } label: {
                    Text("Cancel")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(PremiumPalette.cardRecessed)
                                .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                        )
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
        }
        .padding(10)
        .background { ObsidianCardSurface(elevated: true, cornerRadius: 12) }
    }

    private func providerCard(_ provider: AIProviderUsage) -> some View {
        let chip: (String, Color) = switch provider.status {
        case .observedLocal: ("OBSERVED", PremiumPalette.sage)
        case .detectedNoLogs: ("NO LOGS", PremiumPalette.amber)
        case .notDetected: ("NOT DETECTED", PremiumPalette.inkTertiary)
        }

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5.5) {
                Image(systemName: provider.symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(chip.1)
                    .frame(width: 16)
                Text(provider.title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
                if provider.isCustom {
                    Text("CUSTOM")
                        .font(.system(size: 7.2, weight: .bold, design: .rounded))
                        .tracking(0.4)
                        .foregroundStyle(PremiumPalette.champagne)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1.5)
                        .background(Capsule(style: .continuous).fill(PremiumPalette.champagne.opacity(0.14)))
                }
                Spacer(minLength: 4)
                if let configID = provider.customConfigID {
                    Button {
                        beginEditing(configID: configID)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(PremiumPalette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Edit custom provider")

                    Button {
                        aiUsage.removeCustomProvider(id: configID)
                        if editingConfigID == configID {
                            resetForm()
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(PremiumPalette.rose.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help("Remove custom provider")
                }
                statusPill(text: chip.0, tint: chip.1)
            }

            if case let .observedLocal(input, output, cacheRead, _, estCost) = provider.status {
                HStack(spacing: 4.5) {
                    kpiChip("In", compactTokens(input))
                    kpiChip("Out", compactTokens(output))
                    kpiChip("Cache", compactTokens(cacheRead))
                    Spacer(minLength: 2)
                    if let estCost {
                        Text(String(format: "est. $%.2f", estCost))
                            .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PremiumPalette.amber)
                    }
                }
                if provider.isCustom {
                    Text(provider.detailNote)
                        .font(.system(size: 8.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                        .lineLimit(1)
                }
            } else {
                Text(provider.detailNote)
                    .font(.system(size: 8.8, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background { ObsidianCardSurface(cornerRadius: 12) }
    }

    private func beginEditing(configID: UUID) {
        guard let cfg = aiUsage.customProviderConfig(for: configID) else { return }
        editingConfigID = cfg.id
        draftName = cfg.name
        draftSymbol = cfg.symbol
        draftFolderPath = cfg.logFolderPath ?? ""
        draftInputTokens = cfg.manualInputTokens > 0 ? String(cfg.manualInputTokens) : ""
        draftOutputTokens = cfg.manualOutputTokens > 0 ? String(cfg.manualOutputTokens) : ""
        draftNote = cfg.manualNote ?? ""
        showForm = true
    }

    private func saveCustomProvider() {
        let inVal = Int(draftInputTokens.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let outVal = Int(draftOutputTokens.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        let folder = draftFolderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = draftNote.trimmingCharacters(in: .whitespacesAndNewlines)

        if let editingID = editingConfigID {
            let updated = CustomAIProviderConfig(
                id: editingID,
                name: draftName,
                symbol: draftSymbol,
                logFolderPath: folder.isEmpty ? nil : folder,
                manualInputTokens: max(0, inVal),
                manualOutputTokens: max(0, outVal),
                manualNote: note.isEmpty ? nil : note
            )
            aiUsage.updateCustomProvider(updated)
        } else {
            _ = aiUsage.addCustomProvider(
                name: draftName,
                symbol: draftSymbol,
                logFolderPath: folder.isEmpty ? nil : folder,
                manualInputTokens: max(0, inVal),
                manualOutputTokens: max(0, outVal),
                manualNote: note.isEmpty ? nil : note
            )
        }
        resetForm()
        Task { await aiUsage.refresh() }
    }

    private func resetForm() {
        showForm = false
        editingConfigID = nil
        draftName = ""
        draftSymbol = "cpu.fill"
        draftFolderPath = ""
        draftInputTokens = ""
        draftOutputTokens = ""
        draftNote = ""
    }

    private func kpiChip(_ key: String, _ value: String) -> some View {
        HStack(spacing: 2.5) {
            Text(key)
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkTertiary)
            Text(value)
                .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PremiumPalette.inkPrimary)
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 2)
        .background(Capsule(style: .continuous).fill(Color.white.opacity(0.05)))
    }
}

// MARK: - 17. Local Developer API

private struct DevAPIToolPane: View {
    @ObservedObject var developerAPI: LocalDeveloperAPI
    @State private var copiedCurl = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill((developerAPI.isRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary).opacity(0.16))
                        Circle()
                            .fill(developerAPI.isRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                            .frame(width: 8, height: 8)
                    }
                    .frame(width: 24, height: 24)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("127.0.0.1:\(String(developerAPI.port))")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PremiumPalette.inkPrimary)
                        Text("Loopback HTTP · constant-time Bearer auth")
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                    }
                    Spacer()
                    Toggle(
                        "Local API",
                        isOn: Binding(get: { developerAPI.isEnabled }, set: { developerAPI.setEnabled($0) })
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }

                Rectangle().fill(PremiumPalette.cardStroke).frame(height: 0.5)

                HStack {
                    Text("REQUESTS HANDLED")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .tracking(0.65)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    Spacer()
                    Text("\(developerAPI.requestCount)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }
            }
            .padding(11)
            .background { ObsidianCardSurface(tint: developerAPI.isRunning ? PremiumPalette.sage : nil, cornerRadius: 14) }

            if let error = developerAPI.lastError, !error.isEmpty {
                errorCaption(error)
            }

            HStack(spacing: 6) {
                ToolActionButton(
                    title: copiedCurl ? "Copied curl" : "Copy curl",
                    symbol: copiedCurl ? "checkmark" : "doc.on.doc",
                    tint: copiedCurl ? PremiumPalette.sage : PremiumPalette.pearl,
                    isProminent: true
                ) {
                    let cmd = """
                    curl -sS -X POST http://127.0.0.1:\(developerAPI.port)/v1/notify -H "Authorization: Bearer \(developerAPI.bearerToken)" -H "Content-Type: application/json" -d '{"title":"Build Done","subtitle":"All checks passed","symbol":"checkmark.seal"}'
                    """
                    let board = NSPasteboard.general
                    board.clearContents()
                    if board.setString(cmd, forType: .string) {
                        copiedCurl = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.4))
                            copiedCurl = false
                        }
                    }
                }

                ToolActionButton(title: "Regenerate", symbol: "arrow.triangle.2.circlepath", tint: PremiumPalette.amber) {
                    developerAPI.regenerateToken()
                }
            }
        }
    }
}

// MARK: - 18. Menu Bar Hide

private struct MenuBarHideToolPane: View {
    @ObservedObject var menuBarSeparator: MenuBarSeparatorController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Visual mini menu-bar diagram
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    if !menuBarSeparator.iconsHidden {
                        HStack(spacing: 5) {
                            Image(systemName: "wifi")
                            Image(systemName: "battery.100")
                            Image(systemName: "cloud")
                        }
                        .font(.system(size: 9.5))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    } else {
                        Text("hidden")
                            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.05)))
                    }
                    Rectangle()
                        .fill(PremiumPalette.pearl.opacity(0.5))
                        .frame(width: 1.2, height: 14)
                    Image(systemName: menuBarSeparator.iconsHidden ? "chevron.left" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(PremiumPalette.pearl)
                    Spacer()
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    Text("9:41")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(PremiumPalette.obsidianBottom.opacity(0.8))
                        .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.6))
                )

                Text("Hold ⌘ and drag icons left of the | divider.")
                    .font(.system(size: 9.2, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .padding(11)
            .background { ObsidianCardSurface(cornerRadius: 14) }

            HStack {
                Text("Enable Separator")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                Spacer()
                Toggle(
                    "Enable Separator",
                    isOn: Binding(get: { menuBarSeparator.isEnabled }, set: { menuBarSeparator.setEnabled($0) })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            if menuBarSeparator.isEnabled {
                ToolActionButton(
                    title: menuBarSeparator.iconsHidden ? "Show Left Icons" : "Hide Left Icons",
                    symbol: menuBarSeparator.iconsHidden ? "chevron.right" : "chevron.left",
                    tint: PremiumPalette.pearl,
                    isProminent: true
                ) {
                    menuBarSeparator.toggleHidden()
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("AUTO-REHIDE")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .tracking(0.65)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    HStack(spacing: 4.5) {
                        ForEach(MenuBarSeparatorController.autoRehidePresets, id: \.self) { seconds in
                            ToolPillButton(
                                title: seconds == 0 ? "Off" : "\(seconds)s",
                                tint: PremiumPalette.sage,
                                isActive: menuBarSeparator.autoRehideSeconds == seconds
                            ) {
                                menuBarSeparator.setAutoRehideSeconds(seconds)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background { ObsidianCardSurface(cornerRadius: 12) }
            }
        }
    }
}

// MARK: - 19. Idle Animation Stage

private struct IdleAnimToolPane: View {
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    private let presetStyles: [IdleAnimationSpec.Style] = [.dot, .pulse, .orbit, .wave]

    var body: some View {
        VStack(spacing: 10) {
            // Centered resting-notch live preview stage
            VStack(spacing: 9) {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(Color.black)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                        )
                    IdleNotchAnimationView(spec: idleAnimation.spec, isActive: true, size: 18)
                }
                .frame(width: 96, height: 34)

                VStack(spacing: 1.5) {
                    Text(idleAnimation.spec.name)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text("\(idleAnimation.spec.style.rawValue.capitalized) · \(String(format: "%.1fs cycle", idleAnimation.spec.periodSeconds))")
                        .font(.system(size: 9.2, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background { ObsidianCardSurface(tint: PremiumPalette.champagne, cornerRadius: 15) }

            HStack(spacing: 6) {
                ForEach(presetStyles, id: \.self) { style in
                    let active = idleAnimation.spec.style == style
                    Button {
                        let next = IdleAnimationSpec(
                            name: "Calm \(style.rawValue.capitalized)",
                            style: style,
                            colorHex: idleAnimation.spec.colorHex,
                            periodSeconds: style == .dot ? 3.2 : 2.6,
                            dotCount: style == .wave ? 5 : (style == .orbit ? 3 : 1)
                        )
                        if let data = try? JSONEncoder().encode(next) {
                            _ = idleAnimation.importJSON(data: data, fileName: "\(style.rawValue).json")
                        }
                    } label: {
                        VStack(spacing: 5) {
                            IdleNotchAnimationView(
                                spec: IdleAnimationSpec(name: style.rawValue, style: style, colorHex: idleAnimation.spec.colorHex, periodSeconds: 2.6, dotCount: style == .wave ? 5 : 3),
                                isActive: false,
                                size: 13
                            )
                            Text(style.rawValue.capitalized)
                                .font(.system(size: 9.2, weight: active ? .semibold : .medium, design: .rounded))
                                .foregroundStyle(active ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            ObsidianCardSurface(tint: active ? PremiumPalette.champagne : nil, elevated: active, cornerRadius: 11)
                        }
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            if let error = idleAnimation.lastError, !error.isEmpty {
                errorCaption(error)
            }

            HStack(spacing: 6) {
                ToolActionButton(title: "Import JSON / Lottie…", symbol: "square.and.arrow.down", tint: PremiumPalette.pearl, isProminent: true) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = idleAnimation.importFile(url: url)
                    }
                }
                ToolActionButton(title: "Reset", symbol: "arrow.counterclockwise", tint: PremiumPalette.inkSecondary) {
                    idleAnimation.reset()
                }
            }
        }
    }
}

// MARK: - Shared Obsidian Titanium Components

private func compactTokens(_ count: Int) -> String {
    if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
    if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000.0) }
    return "\(count)"
}

private func statusPill(text: String, tint: Color) -> some View {
    Text(text)
        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.8)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.12))
                .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
        )
        .lineLimit(1)
}

private func errorCaption(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 9.5, weight: .medium, design: .rounded))
        .foregroundStyle(PremiumPalette.rose)
        .lineLimit(2)
}

@MainActor
private func onboardingCard(symbol: String, tint: Color, title: String, detail: String, actionTitle: String, action: @escaping () -> Void) -> some View {
    VStack(spacing: 10) {
        ZStack {
            Circle().fill(tint.opacity(0.14))
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: 48, height: 48)

        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)
            Text(detail)
                .font(.system(size: 10, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
                .multilineTextAlignment(.center)
        }

        ToolActionButton(title: actionTitle, symbol: "checkmark", tint: PremiumPalette.pearl, isProminent: true, action: action)
    }
    .frame(maxWidth: .infinity)
    .padding(14)
    .background { ObsidianCardSurface(tint: tint, cornerRadius: 15) }
}

private func emptyPlaceholder(symbol: String, text: String) -> some View {
    HStack(spacing: 8) {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(PremiumPalette.inkTertiary)
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .rounded))
            .foregroundStyle(PremiumPalette.inkSecondary)
        Spacer(minLength: 0)
    }
    .padding(12)
    .background { ObsidianCardSurface(cornerRadius: 12) }
}

private struct KeycapView: View {
    let label: String
    var large: Bool = false

    var body: some View {
        Text(label)
            .font(.system(size: large ? 15 : 10, weight: .semibold, design: .rounded))
            .foregroundStyle(PremiumPalette.inkPrimary)
            .frame(minWidth: large ? 36 : 22, minHeight: large ? 34 : 20)
            .background(
                RoundedRectangle(cornerRadius: large ? 8 : 5, style: .continuous)
                    .fill(PremiumPalette.cardElevated)
                    .overlay(
                        RoundedRectangle(cornerRadius: large ? 8 : 5, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.28), Color.white.opacity(0.08)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.7
                            )
                    )
            )
    }
}

private struct ToolPillButton: View {
    let title: String
    let tint: Color
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: isActive ? .semibold : .medium, design: .rounded))
                .foregroundStyle(isActive ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(isActive ? tint.opacity(0.20) : PremiumPalette.cardRecessed)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(isActive ? tint.opacity(0.45) : PremiumPalette.cardStroke, lineWidth: 0.55)
                        )
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

private struct ToolActionButton: View {
    let title: String
    let symbol: String
    let tint: Color
    var isProminent: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5.5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isProminent ? PremiumPalette.obsidianBottom : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(isProminent ? tint : PremiumPalette.cardRecessed)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isProminent ? tint.opacity(0.85) : PremiumPalette.cardStroke, lineWidth: 0.55)
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

private struct IconCircleButton: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 28
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(PremiumPalette.cardRecessed)
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct StepperButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.8, weight: .bold))
                .foregroundStyle(PremiumPalette.inkPrimary)
                .frame(width: 19, height: 19)
                .background(
                    Circle()
                        .fill(PremiumPalette.cardRecessed)
                        .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}
