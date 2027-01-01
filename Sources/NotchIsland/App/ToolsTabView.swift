import AppKit
import ApplicationServices
import SwiftUI
import UniformTypeIdentifiers

enum ToolSection: String, CaseIterable, Identifiable {
    case focus
    case notes
    case prompter
    case shortcuts
    case lock
    case calendar
    case mirror
    case snap
    case ai
    case api
    case remind
    case shell
    case keys
    case cameraGuard
    case idle
    case pulse
    case capture
    case quiet
    case menubar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: "Focus"
        case .notes: "Notes"
        case .prompter: "Prompter"
        case .shortcuts: "Shortcuts"
        case .lock: "Lock"
        case .calendar: "Calendar"
        case .mirror: "Mirror"
        case .snap: "Snap"
        case .ai: "AI"
        case .api: "API"
        case .remind: "Remind"
        case .shell: "Shell"
        case .keys: "Keys"
        case .cameraGuard: "Guard"
        case .idle: "Idle"
        case .pulse: "Pulse"
        case .capture: "Capture"
        case .quiet: "Quiet"
        case .menubar: "Bar"
        }
    }

    var localizationKey: String {
        switch self {
        case .focus: "Focus"
        case .notes: "Notes"
        case .prompter: "Teleprompter"
        case .shortcuts: "Shortcuts"
        case .lock: "Clean Lock"
        case .calendar: "Calendar"
        case .mirror: "Mirror"
        case .snap: "Snap"
        case .ai: "AI Usage"
        case .api: "Dev API"
        case .remind: "Reminders"
        case .shell: "Terminal"
        case .keys: "Keystrokes"
        case .cameraGuard: "Camera Guard"
        case .idle: "Idle Animation"
        case .pulse: "System Pulse"
        case .capture: "Screen Capture"
        case .quiet: "Quiet Hours"
        case .menubar: "Menu Bar Hide"
        }
    }

    static let row1: [ToolSection] = [.focus, .notes, .prompter, .shortcuts, .lock]
    static let row2: [ToolSection] = [.calendar, .mirror, .snap, .ai, .api]
    static let row3: [ToolSection] = [.remind, .shell, .keys, .cameraGuard, .idle]
    static let row4: [ToolSection] = [.pulse, .capture, .quiet, .menubar]
}

struct ToolsTabView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var localization: LocalizationSettings
    @State private var selectedSection: ToolSection = .focus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: ActivityModel) {
        self.model = model
        self.localization = model.localization
    }

    var body: some View {
        VStack(spacing: 10) {
            sectionPicker

            Group {
                switch selectedSection {
                case .focus:
                    FocusToolPane(focus: model.focusTimer)
                case .notes:
                    NotesToolPane(scratchpad: model.scratchpad, tray: model.tray)
                case .prompter:
                    PrompterToolPane(teleprompter: model.teleprompter)
                case .shortcuts:
                    ShortcutsToolPane(shortcuts: model.shortcuts)
                case .lock:
                    CleaningLockToolPane(lock: model.cleaningLock)
                case .calendar:
                    CalendarToolPane(calendar: model.calendar)
                case .mirror:
                    MirrorToolPane(cameraMirror: model.cameraMirror)
                case .snap:
                    SnapToolPane(windowSnapper: model.windowSnapper, windowDragSnap: model.windowDragSnap)
                case .ai:
                    AIToolPane(aiUsage: model.aiUsage)
                case .api:
                    DevAPIToolPane(developerAPI: model.developerAPI)
                case .remind:
                    RemindersToolPane(reminders: model.reminders)
                case .shell:
                    TerminalToolPane(terminal: model.terminal)
                case .keys:
                    KeystrokeHUDToolPane(keystrokeHUD: model.keystrokeHUD)
                case .cameraGuard:
                    CameraGuardToolPane(cameraGuard: model.cameraGuard)
                case .idle:
                    IdleAnimToolPane(idleAnimation: model.idleAnimation)
                case .pulse:
                    SystemPulseToolPane(systemPulse: model.systemPulse)
                case .capture:
                    ScreenCaptureToolPane(screenCapture: model.screenCapture, tray: model.tray)
                case .quiet:
                    QuietHoursToolPane(quietHours: model.quietHours)
                case .menubar:
                    MenuBarHideToolPane(menuBarSeparator: model.menuBarSeparator)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sectionPicker: some View {
        VStack(spacing: 2) {
            pickerRow(ToolSection.row1)
            pickerRow(ToolSection.row2)
            pickerRow(ToolSection.row3)
            pickerRow(ToolSection.row4)
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(PremiumPalette.cardRecessed)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55)
                )
        )
    }

    private func pickerRow(_ sections: [ToolSection]) -> some View {
        HStack(spacing: 2) {
            ForEach(sections) { section in
                let isSelected = selectedSection == section
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                        selectedSection = section
                    }
                } label: {
                    let label = localization.languageOverride == "system"
                        ? section.title
                        : localization.tr(section.localizationKey)
                    Text(label)
                        .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .padding(.horizontal, 2)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(PremiumPalette.cardElevated)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.55)
                                    )
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

// MARK: - Focus Pomodoro & Stopwatch

private struct FocusToolPane: View {
    @ObservedObject var focus: FocusTimerController
    @State private var customMinutes: Int = 25

    var body: some View {
        VStack(spacing: 9) {
            // Mode & preset pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(FocusPreset.all) { preset in
                        let isActive = focus.mode == preset.mode && focus.targetDurationSeconds == preset.minutes * 60
                        ToolPillButton(
                            title: "\(preset.minutes)m",
                            subtitle: nil,
                            tint: presetTint(preset.mode),
                            isActive: isActive
                        ) {
                            customMinutes = preset.minutes
                            focus.startPreset(preset)
                        }
                    }
                    ToolPillButton(
                        title: "Stopwatch",
                        subtitle: nil,
                        tint: PremiumPalette.slateBlue,
                        isActive: focus.mode == .stopwatch
                    ) {
                        focus.startStopwatch()
                    }
                }
            }

            // Readout card with live TimelineView only while running (0% idle CPU)
            VStack(spacing: 8) {
                if focus.isRunning {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        readoutRow(at: context.date)
                    }
                } else {
                    readoutRow(at: Date())
                }

                // Controls
                HStack(spacing: 6) {
                    ToolActionButton(
                        title: focus.isRunning ? "Pause" : "Start",
                        symbol: focus.isRunning ? "pause.fill" : "play.fill",
                        tint: PremiumPalette.pearl,
                        isProminent: true
                    ) {
                        focus.togglePlayPause()
                    }

                    ToolActionButton(
                        title: "Reset",
                        symbol: "arrow.counterclockwise",
                        tint: PremiumPalette.inkSecondary
                    ) {
                        focus.reset()
                    }

                    if focus.mode == .stopwatch {
                        ToolActionButton(
                            title: "Lap",
                            symbol: "flag.fill",
                            tint: PremiumPalette.slateBlue
                        ) {
                            focus.recordLap()
                        }
                    } else {
                        ToolActionButton(
                            title: "Skip",
                            symbol: "forward.end.fill",
                            tint: PremiumPalette.amber
                        ) {
                            focus.skipToNextPhase()
                        }
                    }
                }

                // Custom minutes stepper
                HStack(spacing: 6) {
                    Text("Custom")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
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
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 14) }

            // Stats & 7-day chart or stopwatch laps
            if focus.mode == .stopwatch && !focus.laps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LAPS")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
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
                            }
                        }
                    }
                    .frame(maxHeight: 54)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background { ObsidianCardSurface(cornerRadius: 12) }
            } else {
                sevenDayStatsCard
            }
        }
    }

    private func readoutRow(at date: Date) -> some View {
        let isCountdown = focus.mode.isCountdown
        let seconds = isCountdown
            ? focus.displayedRemainingSeconds(at: date)
            : focus.displayedStopwatchElapsed(at: date)
        let progress: Double = isCountdown && focus.targetDurationSeconds > 0
            ? min(1.0, max(0.0, 1.0 - seconds / Double(focus.targetDurationSeconds)))
            : (focus.isRunning ? 0.5 : 0.0)
        let tint = presetTint(focus.mode)

        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.11), lineWidth: 3)
                if isCountdown {
                    Circle()
                        .trim(from: 0, to: CGFloat(progress))
                        .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                } else {
                    Circle()
                        .stroke(tint.opacity(focus.isRunning ? 0.65 : 0.25), lineWidth: 2.5)
                }
                Image(systemName: focus.mode.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(focus.mode.title.uppercased())
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .tracking(0.65)
                    .foregroundStyle(PremiumPalette.inkSecondary)

                Text(formatClock(seconds))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkPrimary)

                if isCountdown {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.10))
                            Capsule(style: .continuous)
                                .fill(tint)
                                .frame(width: progress <= 0 ? 0 : max(4, geo.size.width * CGFloat(progress)))
                        }
                    }
                    .frame(height: 3.5)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sevenDayStatsCard: some View {
        let buckets = focus.sevenDayBuckets()
        let maxMinutes = max(1, buckets.map(\.minutes).max() ?? 1)

        return VStack(spacing: 7) {
            HStack(spacing: 6) {
                statChip(symbol: "flame.fill", text: "\(focus.currentStreakDays)d streak", tint: PremiumPalette.amber)
                statChip(symbol: "clock.fill", text: "\(focus.todayFocusMinutes)m today", tint: PremiumPalette.sage)
                Spacer(minLength: 0)
            }

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(buckets) { bucket in
                    let heightFraction = CGFloat(bucket.minutes) / CGFloat(maxMinutes)
                    VStack(spacing: 3) {
                        Capsule(style: .continuous)
                            .fill(bucket.minutes > 0 ? PremiumPalette.sage.opacity(0.82) : Color.white.opacity(0.10))
                            .frame(maxWidth: .infinity)
                            .frame(height: max(4, 24 * heightFraction))
                        Text(bucket.label)
                            .font(.system(size: 8.5, weight: .medium, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(height: 38, alignment: .bottom)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background { ObsidianCardSurface(cornerRadius: 12) }
    }

    private func statChip(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 3.5) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PremiumPalette.inkPrimary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.12))
                .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
        )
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
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Scratchpad Notes

private struct NotesToolPane: View {
    @ObservedObject var scratchpad: ScratchpadStore
    let tray: DropTrayManager
    @State private var copiedFeedback = false
    @State private var sentFeedback = false

    var body: some View {
        let activeNote = scratchpad.selectedNote ?? scratchpad.sortedNotes.first

        VStack(spacing: 8) {
            // Note chips + add/delete
            HStack(spacing: 5) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(scratchpad.sortedNotes) { note in
                            let isSelected = activeNote?.id == note.id
                            Button {
                                scratchpad.selectedNoteID = note.id
                            } label: {
                                HStack(spacing: 3) {
                                    if note.isPinned {
                                        Image(systemName: "pin.fill")
                                            .font(.system(size: 7.5))
                                            .foregroundStyle(PremiumPalette.amber)
                                    }
                                    Text(note.title.isEmpty ? "Untitled" : note.title)
                                        .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? PremiumPalette.cardElevated : PremiumPalette.cardRecessed)
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(
                                                    isSelected ? Color.white.opacity(0.20) : PremiumPalette.cardStroke,
                                                    lineWidth: 0.5
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                    }
                }

                IconSquareButton(symbol: "plus", tint: PremiumPalette.pearl, help: "New Note") {
                    _ = scratchpad.createNote(title: "Note \(scratchpad.notes.count + 1)", body: "")
                }

                if let activeNote {
                    IconSquareButton(symbol: "trash", tint: PremiumPalette.rose, help: "Delete Note") {
                        scratchpad.deleteNote(id: activeNote.id)
                    }
                }
            }

            if let note = activeNote {
                VStack(spacing: 6) {
                    TextField(
                        "Title",
                        text: Binding(
                            get: { note.title },
                            set: { scratchpad.updateNote(id: note.id, title: $0) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)

                    Rectangle()
                        .fill(PremiumPalette.cardStroke)
                        .frame(height: 0.5)

                    TextEditor(
                        text: Binding(
                            get: { note.body },
                            set: { scratchpad.updateNote(id: note.id, body: $0) }
                        )
                    )
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 11.5, design: note.isMonospace ? .monospaced : .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(height: 92)
                }
                .padding(9)
                .background { ObsidianCardSurface(cornerRadius: 12) }

                // Footer counts & actions
                HStack(spacing: 5) {
                    Text("\(ScratchpadStore.wordCount(note.body))w · \(ScratchpadStore.charCount(note.body))c")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkTertiary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    IconSquareButton(
                        symbol: note.isPinned ? "pin.fill" : "pin",
                        tint: note.isPinned ? PremiumPalette.amber : PremiumPalette.inkSecondary,
                        help: note.isPinned ? "Unpin Note" : "Pin Note"
                    ) {
                        scratchpad.togglePin(id: note.id)
                    }

                    IconSquareButton(
                        symbol: "chevron.left.forwardslash.chevron.right",
                        tint: note.isMonospace ? PremiumPalette.slateBlue : PremiumPalette.inkSecondary,
                        help: "Toggle Monospace"
                    ) {
                        scratchpad.toggleMonospace(id: note.id)
                    }

                    IconSquareButton(
                        symbol: copiedFeedback ? "checkmark" : "doc.on.doc",
                        tint: copiedFeedback ? PremiumPalette.sage : PremiumPalette.inkSecondary,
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
                        HStack(spacing: 3) {
                            Image(systemName: sentFeedback ? "checkmark" : "tray.and.arrow.down")
                                .font(.system(size: 9, weight: .semibold))
                            Text(sentFeedback ? "Sent" : "Shelf")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(sentFeedback ? PremiumPalette.sage : PremiumPalette.pearl)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            Capsule(style: .continuous)
                                .fill(PremiumPalette.cardElevated)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            sentFeedback ? PremiumPalette.sage.opacity(0.45) : PremiumPalette.cardStroke,
                                            lineWidth: 0.5
                                        )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            } else {
                emptyPlaceholder(
                    symbol: "note.text",
                    text: "No notes yet. Tap + to capture a quick thought."
                )
            }
        }
    }
}

// MARK: - Teleprompter Controls

private struct PrompterToolPane: View {
    @ObservedObject var teleprompter: TeleprompterController

    var body: some View {
        let activeScript = teleprompter.selectedScript ?? teleprompter.scripts.first

        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(teleprompter.scripts) { script in
                            let isSelected = activeScript?.id == script.id
                            Button {
                                teleprompter.selectedScriptID = script.id
                            } label: {
                                Text(script.title.isEmpty ? "Untitled" : script.title)
                                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                                    .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(isSelected ? PremiumPalette.cardElevated : PremiumPalette.cardRecessed)
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(
                                                        isSelected ? Color.white.opacity(0.20) : PremiumPalette.cardStroke,
                                                        lineWidth: 0.5
                                                    )
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                    }
                }

                IconSquareButton(symbol: "plus", tint: PremiumPalette.pearl, help: "New Script") {
                    _ = teleprompter.addScript(title: "Script \(teleprompter.scripts.count + 1)", body: "")
                }

                if let activeScript {
                    IconSquareButton(symbol: "trash", tint: PremiumPalette.rose, help: "Delete Script") {
                        teleprompter.deleteScript(id: activeScript.id)
                    }
                }
            }

            if let script = activeScript {
                VStack(spacing: 6) {
                    TextField(
                        "Script Title",
                        text: Binding(
                            get: { script.title },
                            set: { teleprompter.updateScript(id: script.id, title: $0, body: script.body) }
                        )
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)

                    Rectangle()
                        .fill(PremiumPalette.cardStroke)
                        .frame(height: 0.5)

                    TextEditor(
                        text: Binding(
                            get: { script.body },
                            set: { teleprompter.updateScript(id: script.id, title: script.title, body: $0) }
                        )
                    )
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .frame(height: 70)
                }
                .padding(9)
                .background { ObsidianCardSurface(cornerRadius: 12) }
            } else {
                emptyPlaceholder(symbol: "text.alignleft", text: "No scripts yet. Tap + to add one.")
            }

            // Speed / Font / Stealth row
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    StepperButton(symbol: "minus") { teleprompter.adjustSpeed(by: -15) }
                    Text("\(Int(teleprompter.speedWPM.rounded())) wpm")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .frame(minWidth: 46)
                    StepperButton(symbol: "plus") { teleprompter.adjustSpeed(by: 15) }
                }

                Spacer(minLength: 2)

                HStack(spacing: 4) {
                    StepperButton(symbol: "minus") { teleprompter.fontSize -= 1 }
                    Text("\(Int(teleprompter.fontSize.rounded()))pt")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .frame(minWidth: 28)
                    StepperButton(symbol: "plus") { teleprompter.fontSize += 1 }
                }

                IconSquareButton(
                    symbol: teleprompter.stealthFromScreenShare ? "eye.slash.fill" : "eye",
                    tint: teleprompter.stealthFromScreenShare ? PremiumPalette.sage : PremiumPalette.inkSecondary,
                    help: "Hide Teleprompter from Screen Share"
                ) {
                    teleprompter.stealthFromScreenShare.toggle()
                }
            }

            // Primary visibility & playback buttons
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
                    IconSquareButton(symbol: "arrow.counterclockwise", tint: PremiumPalette.inkSecondary, help: "Reset Position") {
                        teleprompter.resetPosition()
                    }
                }
            }
        }
    }
}

// MARK: - Apple Shortcuts Runner

private struct ShortcutsToolPane: View {
    @ObservedObject var shortcuts: ShortcutsRunner

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("APPLE SHORTCUTS")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .tracking(0.65)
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
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        Text("Refresh")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(PremiumPalette.pearl)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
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
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            if !shortcuts.pinnedShortcuts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PINNED")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(PremiumPalette.inkTertiary)
                    ForEach(shortcuts.pinnedShortcuts, id: \.self) { name in
                        shortcutRow(name: name, isPinned: true)
                    }
                }
            }

            if shortcuts.availableShortcuts.isEmpty && shortcuts.pinnedShortcuts.isEmpty {
                emptyPlaceholder(
                    symbol: "bolt.horizontal.circle",
                    text: "Tap Refresh to discover Apple Shortcuts."
                )
            } else if !shortcuts.availableShortcuts.isEmpty {
                let unpinned = shortcuts.availableShortcuts.filter { !shortcuts.isPinned($0) }
                if !unpinned.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AVAILABLE")
                            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(PremiumPalette.inkTertiary)
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 4) {
                                ForEach(unpinned, id: \.self) { name in
                                    shortcutRow(name: name, isPinned: false)
                                }
                            }
                        }
                        .frame(maxHeight: 112)
                    }
                }
            }
        }
    }

    private func shortcutRow(name: String, isPinned: Bool) -> some View {
        let isRunning = shortcuts.runningShortcut == name
        return HStack(spacing: 6) {
            Button {
                Task { _ = await shortcuts.run(name) }
            } label: {
                HStack(spacing: 6) {
                    if isRunning {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "play.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(isPinned ? PremiumPalette.sage : PremiumPalette.pearl)
                    }
                    Text(name)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(shortcuts.runningShortcut != nil)
            .focusEffectDisabled()

            IconSquareButton(
                symbol: isPinned ? "pin.slash" : "pin",
                tint: isPinned ? PremiumPalette.amber : PremiumPalette.inkSecondary,
                help: isPinned ? "Unpin Shortcut" : "Pin Shortcut"
            ) {
                shortcuts.togglePin(name)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background { ObsidianCardSurface(cornerRadius: 10) }
    }
}

// MARK: - Keyboard Cleaning Lock

private struct CleaningLockToolPane: View {
    @ObservedObject var lock: KeyboardCleaningLock
    private let presets = [30, 60, 90]

    var body: some View {
        let trusted = AXIsProcessTrusted()
        let needsPermission = lock.permissionDenied || !trusted

        VStack(spacing: 9) {
            // Duration pills
            HStack(spacing: 6) {
                ForEach(presets, id: \.self) { seconds in
                    ToolPillButton(
                        title: "\(seconds)s",
                        tint: PremiumPalette.amber,
                        isActive: lock.defaultDuration == seconds
                    ) {
                        lock.defaultDuration = seconds
                    }
                }
                Spacer(minLength: 0)
                Text("⌘⎋ unlocks")
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkTertiary)
            }

            // Accessibility status card
            HStack(spacing: 8) {
                Image(systemName: needsPermission ? "hand.raised.fill" : "checkmark.shield.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(needsPermission ? PremiumPalette.amber : PremiumPalette.sage)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(needsPermission ? "Accessibility Required" : "Ready to Lock Keyboard")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text(
                        needsPermission
                            ? "Grant Accessibility so normal keys can be paused safely."
                            : "Trackpad stays active while keys are locked for \(lock.defaultDuration)s."
                    )
                    .font(.system(size: 9.5, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                    .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            if needsPermission {
                ToolActionButton(
                    title: "Open Accessibility Settings",
                    symbol: "gearshape.fill",
                    tint: PremiumPalette.amber
                ) {
                    lock.openAccessibilitySettings()
                }
            }

            if lock.isLocked {
                ToolActionButton(
                    title: "Unlock Keyboard (\(lock.remainingSeconds)s)",
                    symbol: "lock.open.fill",
                    tint: PremiumPalette.rose,
                    isProminent: true
                ) {
                    lock.unlock()
                }
            } else {
                ToolActionButton(
                    title: "Start Cleaning Lock",
                    symbol: "lock.fill",
                    tint: PremiumPalette.pearl,
                    isProminent: true
                ) {
                    _ = lock.start()
                }
            }
        }
    }
}

// MARK: - Calendar Up Next & 1-Tap Meeting Join

private struct CalendarToolPane: View {
    @ObservedObject var calendar: CalendarUpcomingController

    var body: some View {
        let now = Date()

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Calendar Up Next",
                    isOn: Binding(
                        get: { calendar.isEnabled },
                        set: { calendar.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)

                statusChip
            }

            if calendar.accessState == .denied {
                ToolActionButton(
                    title: "Open Calendar Settings",
                    symbol: "gearshape.fill",
                    tint: PremiumPalette.amber
                ) {
                    calendar.openCalendarSettings()
                }
            }

            HStack {
                Text("UP NEXT (24H)")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer()
                if calendar.isEnabled && calendar.accessState == .authorized {
                    Button {
                        calendar.refresh()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9, weight: .semibold))
                            Text("Refresh")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(PremiumPalette.pearl)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(
                            Capsule(style: .continuous)
                                .fill(PremiumPalette.cardElevated)
                                .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                        )
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            if let error = calendar.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            if !calendar.isEnabled {
                emptyPlaceholder(symbol: "calendar", text: "Enable Calendar Up Next to show meetings.")
            } else if calendar.accessState != .authorized {
                emptyPlaceholder(symbol: "lock.shield", text: "Grant Calendar access to display upcoming events.")
            } else if calendar.upcomingEvents.isEmpty {
                emptyPlaceholder(symbol: "calendar.badge.checkmark", text: "No upcoming meetings in the next 24 hours.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(calendar.upcomingEvents) { event in
                            HStack(spacing: 7) {
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text(event.title.isEmpty ? "Untitled Event" : event.title)
                                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                                        .foregroundStyle(PremiumPalette.inkPrimary)
                                        .lineLimit(1)
                                    HStack(spacing: 5) {
                                        Text(event.relativeLabel(now: now))
                                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(PremiumPalette.sage)
                                        if let provider = event.meetingProvider {
                                            Text("· \(provider)")
                                                .font(.system(size: 9.5, design: .rounded))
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
                                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(PremiumPalette.obsidianBottom)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(Capsule(style: .continuous).fill(PremiumPalette.sage))
                                    }
                                    .buttonStyle(.plain)
                                    .focusEffectDisabled()
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background { ObsidianCardSurface(cornerRadius: 10) }
                        }
                    }
                }
                .frame(maxHeight: 132)
            }
        }
    }

    private var statusChip: some View {
        let (text, tint): (String, Color) = switch calendar.accessState {
        case .authorized: ("Allowed", PremiumPalette.sage)
        case .denied: ("Denied", PremiumPalette.rose)
        case .notDetermined: ("Opt-In", PremiumPalette.inkSecondary)
        }
        return Text(text)
            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(0.12))
                    .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
            )
    }
}

// MARK: - Camera Mirror

private struct MirrorToolPane: View {
    @ObservedObject var cameraMirror: CameraMirrorController

    var body: some View {
        let (label, tint): (String, Color) = switch cameraMirror.permissionState {
        case .authorized: ("Authorized", PremiumPalette.sage)
        case .denied: ("Denied", PremiumPalette.rose)
        case .notDetermined: ("Not Requested", PremiumPalette.amber)
        }

        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: cameraMirror.isOpen ? "video.fill" : "video")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(cameraMirror.isOpen ? PremiumPalette.sage : PremiumPalette.pearl)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("Pre-Call Camera Mirror")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text("Closing shuts down capture immediately (LED off).")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                Text(label)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(tint.opacity(0.12))
                            .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
                    )
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            if let error = cameraMirror.errorMessage, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lineLimit(2)
            }

            if cameraMirror.permissionState == .denied {
                ToolActionButton(
                    title: "Open Camera Settings",
                    symbol: "gearshape.fill",
                    tint: PremiumPalette.amber
                ) {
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

// MARK: - Window Snapping

private struct SnapToolPane: View {
    @ObservedObject var windowSnapper: WindowSnapper
    @ObservedObject var windowDragSnap: WindowDragSnapMonitor
    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6)
    ]

    var body: some View {
        let needsPermission = windowSnapper.permissionDenied || windowDragSnap.permissionDenied || !AXIsProcessTrusted()

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("WINDOW SNAPPING")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer()
                Text(needsPermission ? "AX Needed" : "Ready")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(needsPermission ? PremiumPalette.amber : PremiumPalette.sage)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill((needsPermission ? PremiumPalette.amber : PremiumPalette.sage).opacity(0.12))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder((needsPermission ? PremiumPalette.amber : PremiumPalette.sage).opacity(0.28), lineWidth: 0.5)
                            )
                    )
            }

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(WindowSnapZone.allCases) { zone in
                    let isLast = windowSnapper.lastSnapZone == zone
                    Button {
                        _ = windowSnapper.snapFrontmostWindow(to: zone)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: zone.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isLast ? PremiumPalette.slateBlue : PremiumPalette.pearl)
                            Text(zone.title)
                                .font(.system(size: 9, weight: .medium, design: .rounded))
                                .foregroundStyle(PremiumPalette.inkPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background {
                            ObsidianCardSurface(
                                tint: isLast ? PremiumPalette.slateBlue : nil,
                                elevated: isLast,
                                cornerRadius: 10
                            )
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            if let error = windowSnapper.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            Toggle(
                "Drag window to notch",
                isOn: Binding(
                    get: { windowDragSnap.isEnabled },
                    set: { windowDragSnap.setEnabled($0) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .foregroundStyle(PremiumPalette.inkSecondary)

            if needsPermission {
                ToolActionButton(
                    title: "Open Accessibility Settings",
                    symbol: "gearshape.fill",
                    tint: PremiumPalette.amber
                ) {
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

// MARK: - AI Usage (Local Only)

private struct AIToolPane: View {
    @ObservedObject var aiUsage: AIUsageTracker

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("LOCAL AI LOGS")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer()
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
                        Text("Scan Local Logs")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(PremiumPalette.pearl)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PremiumPalette.cardElevated)
                            .overlay(Capsule(style: .continuous).strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5))
                    )
                }
                .buttonStyle(.plain)
                .disabled(aiUsage.isRefreshing)
                .focusEffectDisabled()
            }

            VStack(spacing: 5) {
                ForEach(aiUsage.providers) { provider in
                    providerRow(provider)
                }
            }
        }
    }

    private func providerRow(_ provider: AIProviderUsage) -> some View {
        let chip: (String, Color) = switch provider.status {
        case .observedLocal: ("Observed", PremiumPalette.sage)
        case .detectedNoLogs: ("No logs", PremiumPalette.amber)
        case .notDetected: ("Not detected", PremiumPalette.inkTertiary)
        }

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: provider.id.symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(chip.1)
                    .frame(width: 14)
                Text(provider.id.title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                Spacer(minLength: 4)
                Text(chip.0)
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(chip.1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule(style: .continuous)
                            .fill(chip.1.opacity(0.12))
                            .overlay(Capsule(style: .continuous).strokeBorder(chip.1.opacity(0.28), lineWidth: 0.5))
                    )
            }

            if case let .observedLocal(input, output, cacheRead, sessions, estCost) = provider.status {
                HStack(spacing: 6) {
                    Text("In \(compactCount(input)) · Out \(compactCount(output)) · Cache \(compactCount(cacheRead))")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    Spacer(minLength: 2)
                    if let estCost {
                        Text(String(format: "est. $%.2f", estCost))
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PremiumPalette.amber)
                    } else {
                        Text("\(sessions)s")
                            .font(.system(size: 9, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                    }
                }
            }

            Text(provider.detailNote)
                .font(.system(size: 8.5, design: .rounded))
                .foregroundStyle(PremiumPalette.inkTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background { ObsidianCardSurface(cornerRadius: 10) }
    }

    private func compactCount(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
        if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000.0) }
        return "\(count)"
    }
}

// MARK: - Local Developer API

private struct DevAPIToolPane: View {
    @ObservedObject var developerAPI: LocalDeveloperAPI
    @State private var copiedCurl = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Local API (Off by Default)",
                    isOn: Binding(
                        get: { developerAPI.isEnabled },
                        set: { developerAPI.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)

                let chipColor = developerAPI.isRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary
                Text(developerAPI.isRunning ? "Live" : "Off")
                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(chipColor)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(chipColor.opacity(0.12))
                            .overlay(Capsule(style: .continuous).strokeBorder(chipColor.opacity(0.28), lineWidth: 0.5))
                    )
            }

            HStack(spacing: 8) {
                Image(systemName: "network")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(developerAPI.isRunning ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("127.0.0.1:\(String(developerAPI.port))")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text("Loopback-only HTTP · Bearer auth")
                        .font(.system(size: 9, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer(minLength: 4)
                Text("\(developerAPI.requestCount) req")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .padding(10)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            if let error = developerAPI.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                ToolActionButton(
                    title: copiedCurl ? "Copied curl" : "Copy curl",
                    symbol: copiedCurl ? "checkmark" : "doc.on.doc",
                    tint: copiedCurl ? PremiumPalette.sage : PremiumPalette.pearl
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

                ToolActionButton(
                    title: "Regenerate Token",
                    symbol: "arrow.triangle.2.circlepath",
                    tint: PremiumPalette.amber
                ) {
                    developerAPI.regenerateToken()
                }
            }
        }
    }
}

// MARK: - Apple Reminders Quick Capture & Due List

private struct RemindersToolPane: View {
    @ObservedObject var reminders: RemindersController
    @State private var draftTitle = ""

    var body: some View {
        let now = Date()

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Reminders",
                    isOn: Binding(
                        get: { reminders.isEnabled },
                        set: { reminders.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)

                accessChip
            }

            if reminders.accessState == .denied {
                ToolActionButton(
                    title: "Open Reminders Settings",
                    symbol: "gearshape.fill",
                    tint: PremiumPalette.amber
                ) {
                    reminders.openRemindersSettings()
                }
            }

            if reminders.isEnabled && reminders.accessState == .authorized {
                HStack(spacing: 5) {
                    TextField("Quick add reminder…", text: $draftTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background { ObsidianCardSurface(cornerRadius: 8) }
                        .onSubmit(submitDraft)

                    Button(action: submitDraft) {
                        Text("Add")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(PremiumPalette.obsidianBottom)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule(style: .continuous).fill(PremiumPalette.pearl))
                    }
                    .buttonStyle(.plain)
                    .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .focusEffectDisabled()

                    IconSquareButton(
                        symbol: "arrow.clockwise",
                        tint: PremiumPalette.inkSecondary,
                        help: "Refresh Reminders"
                    ) {
                        reminders.refresh()
                    }
                }
            }

            if let error = reminders.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            if !reminders.isEnabled {
                emptyPlaceholder(symbol: "checklist", text: "Enable Reminders to capture and view due tasks.")
            } else if reminders.accessState != .authorized {
                emptyPlaceholder(symbol: "lock.shield", text: "Grant Reminders access to load your list.")
            } else if reminders.reminders.isEmpty {
                emptyPlaceholder(symbol: "checkmark.circle", text: "No upcoming reminders due in the next 7 days.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(reminders.reminders) { item in
                            HStack(spacing: 7) {
                                Button {
                                    Task { await reminders.toggleComplete(id: item.id) }
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(item.isCompleted ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()

                                Text(item.title)
                                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(item.isCompleted ? PremiumPalette.inkTertiary : PremiumPalette.inkPrimary)
                                    .strikethrough(item.isCompleted)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                if let due = item.dueLabel(now: now) {
                                    Text(due)
                                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(due == "Overdue" ? PremiumPalette.rose : PremiumPalette.amber)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background { ObsidianCardSurface(cornerRadius: 9) }
                        }
                    }
                }
                .frame(maxHeight: 118)
            }
        }
    }

    private func submitDraft() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        draftTitle = ""
        Task { _ = await reminders.addReminder(title: trimmed) }
    }

    private var accessChip: some View {
        let (text, tint): (String, Color) = switch reminders.accessState {
        case .authorized: ("Allowed", PremiumPalette.sage)
        case .denied: ("Denied", PremiumPalette.rose)
        case .notDetermined: ("Opt-In", PremiumPalette.inkSecondary)
        }
        return statusPill(text: text, tint: tint)
    }
}

// MARK: - Notch Terminal (Real PTY Shell)

private struct TerminalToolPane: View {
    @ObservedObject var terminal: NotchTerminalController
    @State private var commandText = ""

    var body: some View {
        let shellName = URL(fileURLWithPath: terminal.currentShell).lastPathComponent

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                statusPill(text: shellName, tint: terminal.isRunning ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                Spacer(minLength: 4)
                if terminal.isRunning {
                    ToolPillButton(title: "Ctrl-C", tint: PremiumPalette.amber, isActive: false) {
                        terminal.sendInterrupt()
                    }
                    ToolPillButton(title: "Clear", tint: PremiumPalette.inkSecondary, isActive: false) {
                        terminal.clearOutput()
                    }
                    ToolPillButton(title: "Stop", tint: PremiumPalette.rose, isActive: true) {
                        terminal.stop()
                    }
                } else {
                    ToolPillButton(title: "Start Shell", tint: PremiumPalette.pearl, isActive: true) {
                        terminal.start()
                    }
                }
            }

            if let error = terminal.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(terminal.outputText.isEmpty ? (terminal.isRunning ? "Session ready…" : "Tap Start Shell to open an interactive PTY.") : terminal.outputText)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(terminal.outputText.isEmpty ? PremiumPalette.inkTertiary : PremiumPalette.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                        Color.clear
                            .frame(height: 1)
                            .id("terminal-end")
                    }
                    .padding(7)
                }
                .frame(height: 98)
                .background { ObsidianCardSurface(cornerRadius: 10) }
                .onChange(of: terminal.outputText) { _, _ in
                    proxy.scrollTo("terminal-end", anchor: .bottom)
                }
            }

            HStack(spacing: 5) {
                Text("$")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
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
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background { ObsidianCardSurface(cornerRadius: 8) }
        }
    }
}

// MARK: - Keystroke HUD

private struct KeystrokeHUDToolPane: View {
    @ObservedObject var keystrokeHUD: KeystrokeHUDController

    var body: some View {
        let needsPermission = keystrokeHUD.permissionDenied || !AXIsProcessTrusted()

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Keystroke HUD (Off by Default)",
                    isOn: Binding(
                        get: { keystrokeHUD.isEnabled },
                        set: { keystrokeHUD.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)

                statusPill(
                    text: needsPermission ? "AX Needed" : "Ready",
                    tint: needsPermission ? PremiumPalette.amber : PremiumPalette.sage
                )
            }

            HStack(spacing: 6) {
                Toggle(
                    "Show plain characters",
                    isOn: $keystrokeHUD.showPlainCharacters
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)

                Spacer(minLength: 4)

                if keystrokeHUD.isSecureInputActive {
                    statusPill(text: "Secure Input Active", tint: PremiumPalette.amber)
                }
            }
            .padding(9)
            .background { ObsidianCardSurface(cornerRadius: 11) }

            Text("Automatically pauses and clears keycaps inside password fields and sudo prompts.")
                .font(.system(size: 9.5, design: .rounded))
                .foregroundStyle(PremiumPalette.inkTertiary)
                .lineLimit(2)

            if needsPermission {
                ToolActionButton(
                    title: "Open Accessibility Settings",
                    symbol: "gearshape.fill",
                    tint: PremiumPalette.amber
                ) {
                    keystrokeHUD.openAccessibilitySettings()
                }
            }
        }
    }
}

// MARK: - Camera Guard

private struct CameraGuardToolPane: View {
    @ObservedObject var cameraGuard: CameraGuardController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Camera Guard (Off by Default)",
                    isOn: Binding(
                        get: { cameraGuard.isEnabled },
                        set: { cameraGuard.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)

                statusPill(
                    text: cameraGuard.isCameraInUse ? "Active" : "Idle",
                    tint: cameraGuard.isCameraInUse ? PremiumPalette.sage : PremiumPalette.inkSecondary
                )
            }

            Text(cameraGuard.capabilityNote)
                .font(.system(size: 9, design: .rounded))
                .foregroundStyle(PremiumPalette.inkTertiary)
                .lineLimit(2)

            HStack(spacing: 6) {
                ToolActionButton(
                    title: "Privacy Settings",
                    symbol: "hand.raised.fill",
                    tint: PremiumPalette.amber
                ) {
                    cameraGuard.openCameraPrivacySettings()
                }
                ToolActionButton(
                    title: "Clear Log",
                    symbol: "trash",
                    tint: PremiumPalette.inkSecondary
                ) {
                    cameraGuard.clearLog()
                }
            }

            if cameraGuard.events.isEmpty {
                emptyPlaceholder(symbol: "camera.metering.none", text: "No camera activation events logged.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(cameraGuard.events) { event in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(event.isActive ? PremiumPalette.sage : PremiumPalette.inkTertiary)
                                    .frame(width: 5.5, height: 5.5)
                                Text(event.note)
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .foregroundStyle(PremiumPalette.inkPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(event.timestamp, format: .dateTime.hour().minute().second())
                                    .font(.system(size: 9, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(PremiumPalette.inkTertiary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background { ObsidianCardSurface(cornerRadius: 8) }
                        }
                    }
                }
                .frame(maxHeight: 92)
            }
        }
    }
}

// MARK: - Closed-Notch Idle Animation

private struct IdleAnimToolPane: View {
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    private let presetStyles: [IdleAnimationSpec.Style] = [.dot, .pulse, .orbit, .wave]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ZStack {
                    Capsule(style: .continuous)
                        .fill(PremiumPalette.obsidianBottom)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.6)
                        )
                    IdleNotchAnimationView(spec: idleAnimation.spec, isActive: true, size: 18)
                }
                .frame(width: 64, height: 32)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(idleAnimation.spec.name)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .lineLimit(1)
                    Text("Style: \(idleAnimation.spec.style.rawValue) · \(String(format: "%.1fs", idleAnimation.spec.periodSeconds))")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background { ObsidianCardSurface(cornerRadius: 12) }

            HStack(spacing: 5) {
                ForEach(presetStyles, id: \.self) { style in
                    ToolPillButton(
                        title: style.rawValue.capitalized,
                        tint: PremiumPalette.pearl,
                        isActive: idleAnimation.spec.style == style
                    ) {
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
                    }
                }
            }

            if let error = idleAnimation.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                ToolActionButton(
                    title: "Import JSON / Lottie…",
                    symbol: "square.and.arrow.down",
                    tint: PremiumPalette.pearl
                ) {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.json]
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = idleAnimation.importFile(url: url)
                    }
                }

                ToolActionButton(
                    title: "Reset",
                    symbol: "arrow.counterclockwise",
                    tint: PremiumPalette.inkSecondary
                ) {
                    idleAnimation.reset()
                }
            }
        }
    }
}

// MARK: - System Pulse (Live CPU / RAM / Network)

private struct SystemPulseToolPane: View {
    @ObservedObject var systemPulse: SystemPulseController

    var body: some View {
        let latest = systemPulse.latest

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                pulseMetricCard(
                    title: "CPU",
                    value: latest.map { "\($0.cpuPercent)%" } ?? "—",
                    tint: PremiumPalette.slateBlue
                )
                pulseMetricCard(
                    title: "RAM",
                    value: latest.map { "\($0.memoryPercent)%" } ?? "—",
                    tint: PremiumPalette.sage
                )
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(PremiumPalette.sage)
                    Text(SystemPulseController.formatThroughput(bytesPerSec: latest?.rxBytesPerSec ?? 0))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(PremiumPalette.amber)
                    Text(SystemPulseController.formatThroughput(bytesPerSec: latest?.txBytesPerSec ?? 0))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background { ObsidianCardSurface(cornerRadius: 10) }

            Canvas { context, size in
                let samples = systemPulse.samples
                guard samples.count >= 2 else { return }

                let cpuPath = sparklinePath(
                    values: samples.map { Double($0.cpuPercent) },
                    in: size
                )
                let ramPath = sparklinePath(
                    values: samples.map { Double($0.memoryPercent) },
                    in: size
                )

                context.stroke(ramPath, with: .color(PremiumPalette.sage.opacity(0.75)), lineWidth: 1.4)
                context.stroke(cpuPath, with: .color(PremiumPalette.slateBlue.opacity(0.95)), lineWidth: 1.6)
            }
            .frame(height: 50)
            .padding(6)
            .background { ObsidianCardSurface(cornerRadius: 10) }

            HStack(spacing: 8) {
                legendDot(color: PremiumPalette.slateBlue, label: "CPU")
                legendDot(color: PremiumPalette.sage, label: "RAM")
                Spacer(minLength: 0)
                Text("Stops when closed (0% idle)")
                    .font(.system(size: 8.5, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkTertiary)
            }
        }
        .onAppear {
            systemPulse.startMonitoring()
        }
        .onDisappear {
            systemPulse.stop()
        }
    }

    private func pulseMetricCard(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PremiumPalette.inkPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background { ObsidianCardSurface(cornerRadius: 11) }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(label)
                .font(.system(size: 8.5, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
        }
    }

    private func sparklinePath(values: [Double], in size: CGSize) -> Path {
        var path = Path()
        guard values.count >= 2 else { return path }
        let stepX = size.width / CGFloat(values.count - 1)
        for (index, raw) in values.enumerated() {
            let clamped = min(100, max(0, raw)) / 100.0
            let x = CGFloat(index) * stepX
            let y = size.height - CGFloat(clamped) * size.height
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

// MARK: - One-Tap Screen Capture

private struct ScreenCaptureToolPane: View {
    @ObservedObject var screenCapture: ScreenCaptureController
    let tray: DropTrayManager

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SCREEN CAPTURE")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(PremiumPalette.inkTertiary)
                Spacer()
                if screenCapture.isCapturing {
                    ProgressView().controlSize(.mini)
                }
            }

            HStack(spacing: 6) {
                ForEach(ScreenCaptureMode.allCases) { mode in
                    Button {
                        Task { _ = await screenCapture.capture(mode: mode, tray: tray) }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PremiumPalette.pearl)
                            Text(mode.title)
                                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                .foregroundStyle(PremiumPalette.inkPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background { ObsidianCardSurface(cornerRadius: 11) }
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(screenCapture.isCapturing)
                    .focusEffectDisabled()
                }
            }

            Text("Copies PNG to clipboard and stages it in File Tray.")
                .font(.system(size: 9, design: .rounded))
                .foregroundStyle(PremiumPalette.inkTertiary)

            if let error = screenCapture.lastError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.rose)
                    .lineLimit(2)
            }

            if let last = screenCapture.lastCapturedURL {
                statusPill(text: last.lastPathComponent, tint: PremiumPalette.sage)
            }
        }
    }
}

// MARK: - Quiet Hours & FaceTime

private struct QuietHoursToolPane: View {
    @ObservedObject var quietHours: FocusQuietHoursController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Manual Quiet Mute",
                    isOn: Binding(
                        get: { quietHours.manualQuietMode },
                        set: { quietHours.setManualQuietMode($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)
                statusPill(
                    text: quietHours.shouldSuppressAlert() ? "Quiet" : "Normal",
                    tint: quietHours.shouldSuppressAlert() ? PremiumPalette.amber : PremiumPalette.sage
                )
            }

            VStack(spacing: 6) {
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
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                HStack(spacing: 6) {
                    Text("Start")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    StepperButton(symbol: "minus") { shiftHour(isStart: true, delta: -1) }
                    Text(String(format: "%02d:00", quietHours.schedule.startHour))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    StepperButton(symbol: "plus") { shiftHour(isStart: true, delta: 1) }

                    Spacer(minLength: 2)

                    Text("End")
                        .font(.system(size: 9.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    StepperButton(symbol: "minus") { shiftHour(isStart: false, delta: -1) }
                    Text(String(format: "%02d:00", quietHours.schedule.endHour))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    StepperButton(symbol: "plus") { shiftHour(isStart: false, delta: 1) }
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
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
            }
            .padding(9)
            .background { ObsidianCardSurface(cornerRadius: 11) }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: "video.badge.waveform")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(quietHours.faceTimeRunning ? PremiumPalette.sage : PremiumPalette.inkSecondary)
                    Text("FaceTime")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    statusPill(
                        text: quietHours.faceTimeRunning ? "Running" : "Idle",
                        tint: quietHours.faceTimeRunning ? PremiumPalette.sage : PremiumPalette.inkTertiary
                    )
                }
                Text(quietHours.callIslandNote)
                    .font(.system(size: 8.5, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkTertiary)
                    .lineLimit(3)
                ToolActionButton(
                    title: "Open FaceTime",
                    symbol: "arrow.up.forward.app",
                    tint: PremiumPalette.pearl
                ) {
                    quietHours.openFaceTime()
                }
            }
            .padding(9)
            .background { ObsidianCardSurface(cornerRadius: 11) }
        }
        .onAppear {
            quietHours.refreshFaceTimePresence()
        }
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

// MARK: - Menu-Bar Icon Hiding

private struct MenuBarHideToolPane: View {
    @ObservedObject var menuBarSeparator: MenuBarSeparatorController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Toggle(
                    "Menu Bar Hide (Off by Default)",
                    isOn: Binding(
                        get: { menuBarSeparator.isEnabled },
                        set: { menuBarSeparator.setEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary)

                Spacer(minLength: 4)
                statusPill(
                    text: menuBarSeparator.isEnabled ? "On" : "Off",
                    tint: menuBarSeparator.isEnabled ? PremiumPalette.sage : PremiumPalette.inkTertiary
                )
            }

            if menuBarSeparator.isEnabled {
                ToolActionButton(
                    title: menuBarSeparator.iconsHidden ? "Show Left Icons" : "Hide Left Icons",
                    symbol: menuBarSeparator.iconsHidden ? "chevron.right" : "chevron.left",
                    tint: PremiumPalette.pearl,
                    isProminent: true
                ) {
                    menuBarSeparator.toggleHidden()
                }
            }

            Text("Hold ⌘ and drag menu-bar icons to the left of the vertical | separator, then tap Hide to collapse them cleanly.")
                .font(.system(size: 9.5, design: .rounded))
                .foregroundStyle(PremiumPalette.inkSecondary)
                .lineLimit(3)
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { ObsidianCardSurface(cornerRadius: 11) }
        }
    }
}

private func statusPill(text: String, tint: Color) -> some View {
    Text(text)
        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
        .foregroundStyle(tint)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2.5)
        .background(
            Capsule(style: .continuous)
                .fill(tint.opacity(0.12))
                .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.28), lineWidth: 0.5))
        )
}

// MARK: - Shared Obsidian Titanium Controls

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

private struct ToolPillButton: View {
    let title: String
    var subtitle: String? = nil
    let tint: Color
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 10, weight: isActive ? .semibold : .medium, design: .rounded))
                    .foregroundStyle(isActive ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 8.5, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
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
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isProminent ? PremiumPalette.obsidianBottom : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(
                Capsule(style: .continuous)
                    .fill(isProminent ? tint : PremiumPalette.cardRecessed)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(isProminent ? tint.opacity(0.8) : PremiumPalette.cardStroke, lineWidth: 0.55)
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

private struct IconSquareButton: View {
    let symbol: String
    let tint: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(PremiumPalette.cardRecessed)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.5)
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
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
                .font(.system(size: 9, weight: .bold))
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
