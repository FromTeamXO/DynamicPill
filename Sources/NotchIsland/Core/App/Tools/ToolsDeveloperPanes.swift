import AppKit
import SwiftUI

// MARK: - 16. AI Usage

struct AIToolPane: View {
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

struct DevAPIToolPane: View {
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
