import AppKit
import ApplicationServices
import SwiftUI

enum ToolSection: String, CaseIterable, Identifiable {
    case focus
    case notes
    case prompter
    case shortcuts
    case lock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: "Focus"
        case .notes: "Notes"
        case .prompter: "Prompter"
        case .shortcuts: "Shortcuts"
        case .lock: "Lock"
        }
    }
}

struct ToolsTabView: View {
    @ObservedObject var model: ActivityModel
    @State private var selectedSection: ToolSection = .focus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sectionPicker: some View {
        HStack(spacing: 2) {
            ForEach(ToolSection.allCases) { section in
                let isSelected = selectedSection == section
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                        selectedSection = section
                    }
                } label: {
                    Text(section.title)
                        .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(isSelected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 2)
                        .background {
                            if isSelected {
                                Capsule(style: .continuous)
                                    .fill(PremiumPalette.cardElevated)
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.55)
                                    )
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2.5)
        .background(
            Capsule(style: .continuous)
                .fill(PremiumPalette.cardRecessed)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55)
                )
        )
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
