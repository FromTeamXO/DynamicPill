import SwiftUI

// MARK: - 1. Focus Studio

struct FocusToolPane: View {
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

struct NotesToolPane: View {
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
