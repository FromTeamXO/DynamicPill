import SwiftUI

// MARK: - 3. Teleprompter

struct PrompterToolPane: View {
    @ObservedObject var teleprompter: TeleprompterController
    let onOpenOverlay: () -> Void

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
                    let opening = !teleprompter.isVisible
                    teleprompter.toggleVisibility()
                    if opening { onOpenOverlay() }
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

            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(PremiumPalette.slateBlue.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(PremiumPalette.slateBlue.opacity(0.32), lineWidth: 0.55)
                        )
                    Image(systemName: "sparkles")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.pearl)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text("Teleprompter AI")
                            .font(.system(size: 10.8, weight: .semibold, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkPrimary)
                        Text("PRO")
                            .font(.system(size: 7.5, weight: .bold, design: .rounded))
                            .tracking(0.55)
                            .foregroundStyle(PremiumPalette.obsidianBottom)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(PremiumPalette.pearl.opacity(0.88)))
                    }
                    Text("Script drafting, tone polish & voice-cue pacing — coming in Pro.")
                        .font(.system(size: 9.2, design: .rounded))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background {
                ObsidianCardSurface(tint: PremiumPalette.slateBlue, cornerRadius: 13)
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

struct RemindersToolPane: View {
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
