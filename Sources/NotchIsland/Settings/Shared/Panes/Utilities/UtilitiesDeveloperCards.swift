import AppKit
import SwiftUI

extension SettingsUtilitiesPane {
    var aiUsageCard: some View {
        CyberGlassCard(
            title: "AI Usage (Local Only)",
            subtitle: "Scans local logs on demand — zero network calls or invented quotas.",
            icon: "sparkles",
            accent: CyberPalette.neonAmber
        ) {
            HStack(spacing: 10) {
                CyberPillButton(
                    aiUsage.isRefreshing ? "Scanning…" : "Refresh Local Logs",
                    icon: "arrow.clockwise",
                    accent: CyberPalette.neonAmber
                ) {
                    Task { await aiUsage.refresh() }
                }
                .disabled(aiUsage.isRefreshing)
                .opacity(aiUsage.isRefreshing ? 0.6 : 1.0)

                if aiUsage.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()

                CyberPillButton(
                    showAIProviderForm ? "Close Form" : "+ Add Provider",
                    icon: showAIProviderForm ? "xmark" : "plus",
                    accent: CyberPalette.auroraCyan,
                    style: showAIProviderForm ? .glass : .primary
                ) {
                    if showAIProviderForm {
                        resetAIProviderForm()
                    } else {
                        editingAIProviderID = nil
                        aiFormName = ""
                        aiFormSymbol = "cpu.fill"
                        aiFormLogFolder = ""
                        aiFormManualInput = ""
                        aiFormManualOutput = ""
                        aiFormManualNote = ""
                        showAIProviderForm = true
                    }
                }
            }

            if showAIProviderForm {
                aiCustomProviderForm
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            ForEach(aiUsage.providers) { provider in
                aiProviderRow(provider)
            }
        }
    }

    private var aiCustomProviderForm: some View {
        let canSave = AIUsageTracker.sanitizedCustomName(aiFormName) != nil
        return VStack(alignment: .leading, spacing: 9) {
            Text(editingAIProviderID == nil ? "Add Custom AI Provider" : "Edit Custom AI Provider")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))

            TextField("Provider name (e.g. Gemini CLI, Ollama, Windsurf)", text: $aiFormName)
                .textFieldStyle(.roundedBorder)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(AIUsageTracker.allowedCustomSymbols, id: \.self) { symbol in
                        let selected = aiFormSymbol == symbol
                        Button {
                            aiFormSymbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(selected ? CyberPalette.obsidian : Color.white.opacity(0.84))
                                .frame(width: 28, height: 28)
                                .background(
                                    selected ? CyberPalette.auroraCyan : Color.white.opacity(0.07),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? CyberPalette.auroraCyan : Color.white.opacity(0.14), lineWidth: 0.7)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Icon \(symbol)")
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Local JSONL log folder (optional)", text: $aiFormLogFolder)
                    .textFieldStyle(.roundedBorder)
                CyberPillButton("Choose…", icon: "folder", accent: CyberPalette.neonSky) {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    if panel.runModal() == .OK, let url = panel.url {
                        aiFormLogFolder = url.path
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("Manual input tokens", text: $aiFormManualInput)
                    .textFieldStyle(.roundedBorder)
                TextField("Manual output tokens", text: $aiFormManualOutput)
                    .textFieldStyle(.roundedBorder)
            }

            TextField("Note (optional)", text: $aiFormManualNote)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 8) {
                Spacer()
                CyberPillButton("Cancel", accent: Color.white.opacity(0.75)) {
                    resetAIProviderForm()
                }
                CyberPillButton("Save", icon: "checkmark", accent: CyberPalette.neonMint, style: canSave ? .primary : .glass) {
                    saveAIProviderForm()
                }
                .disabled(!canSave)
                .opacity(canSave ? 1.0 : 0.45)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(CyberPalette.auroraCyan.opacity(0.24), lineWidth: 0.75)
        )
    }

    private func beginEditingAIProvider(id: UUID) {
        guard let config = aiUsage.customProviderConfig(for: id) else { return }
        editingAIProviderID = config.id
        aiFormName = config.name
        aiFormSymbol = config.symbol
        aiFormLogFolder = config.logFolderPath ?? ""
        aiFormManualInput = config.manualInputTokens > 0 ? "\(config.manualInputTokens)" : ""
        aiFormManualOutput = config.manualOutputTokens > 0 ? "\(config.manualOutputTokens)" : ""
        aiFormManualNote = config.manualNote ?? ""
        showAIProviderForm = true
    }

    private func resetAIProviderForm() {
        showAIProviderForm = false
        editingAIProviderID = nil
        aiFormName = ""
        aiFormSymbol = "cpu.fill"
        aiFormLogFolder = ""
        aiFormManualInput = ""
        aiFormManualOutput = ""
        aiFormManualNote = ""
    }

    private func saveAIProviderForm() {
        guard let cleanName = AIUsageTracker.sanitizedCustomName(aiFormName) else { return }
        let trimmedFolder = aiFormLogFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder: String? = trimmedFolder.isEmpty ? nil : trimmedFolder
        let inTokens = max(0, Int(aiFormManualInput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
        let outTokens = max(0, Int(aiFormManualOutput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)
        let trimmedNote = aiFormManualNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let note: String? = trimmedNote.isEmpty ? nil : trimmedNote

        if let editID = editingAIProviderID {
            let updated = CustomAIProviderConfig(
                id: editID,
                name: cleanName,
                symbol: aiFormSymbol,
                logFolderPath: folder,
                manualInputTokens: inTokens,
                manualOutputTokens: outTokens,
                manualNote: note
            )
            aiUsage.updateCustomProvider(updated)
        } else {
            _ = aiUsage.addCustomProvider(
                name: cleanName,
                symbol: aiFormSymbol,
                logFolderPath: folder,
                manualInputTokens: inTokens,
                manualOutputTokens: outTokens,
                manualNote: note
            )
        }
        resetAIProviderForm()
        Task { await aiUsage.refresh() }
    }

    private func aiProviderRow(_ provider: AIProviderUsage) -> some View {
        let chipText: String
        let chipColor: Color
        let detailText: String
        switch provider.status {
        case .observedLocal(let input, let output, let cacheRead, let sessions, let estCost):
            let total = input + output + cacheRead
            chipText = "\(Self.compactTokenString(total)) tok"
            chipColor = CyberPalette.neonMint
            let costPart = estCost.map { String(format: " · est. $%.2f", $0) } ?? ""
            detailText = "\(sessions) sessions\(costPart) · \(provider.detailNote)"
        case .detectedNoLogs:
            chipText = "NO LOGS"
            chipColor = CyberPalette.neonSky
            detailText = provider.detailNote
        case .notDetected:
            chipText = "NOT DETECTED"
            chipColor = Color.white.opacity(0.48)
            detailText = provider.detailNote
        }

        return HStack(spacing: 10) {
            Image(systemName: provider.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(chipColor)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(provider.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                    if provider.isCustom {
                        CyberStatusChip(text: "CUSTOM", color: CyberPalette.auroraCyan)
                    }
                }
                Text(detailText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.54))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            CyberStatusChip(text: chipText, color: chipColor)
            if provider.isCustom, let customID = provider.customConfigID {
                Button {
                    beginEditingAIProvider(id: customID)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(CyberPalette.neonSky.opacity(0.85))
                .accessibilityLabel("Edit \(provider.title)")

                Button {
                    if editingAIProviderID == customID {
                        resetAIProviderForm()
                    }
                    aiUsage.removeCustomProvider(id: customID)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(CyberPalette.neonCoral.opacity(0.80))
                .accessibilityLabel("Remove \(provider.title)")
            }
        }
        .padding(.vertical, 2)
    }

    private static func compactTokenString(_ count: Int) -> String {
        if count >= 1_000_000 {
            return String(format: "%.1fM", Double(count) / 1_000_000.0)
        }
        if count >= 1_000 {
            return String(format: "%.1fk", Double(count) / 1_000.0)
        }
        return "\(count)"
    }

    var developerAPICard: some View {
        let badge = developerAPI.isRunning ? "127.0.0.1:\(developerAPI.port)" : "OFF"
        return CyberGlassCard(
            title: "Local Developer API",
            subtitle: "Loopback-only HTTP notifications. Disabled by default.",
            icon: "chevron.left.forwardslash.chevron.right",
            accent: CyberPalette.neonMint,
            badge: badge
        ) {
            CyberToggleRow(
                icon: "network",
                title: "Enable Local Developer API",
                subtitle: "Binds strictly to 127.0.0.1 and requires a Bearer token.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { developerAPI.isEnabled },
                    set: { developerAPI.setEnabled($0) }
                )
            )

            utilityStepperRow(
                label: "Port",
                valueText: "\(developerAPI.port)",
                accent: CyberPalette.neonMint,
                canDecrement: developerAPI.port > LocalDeveloperAPI.minPort,
                canIncrement: developerAPI.port < LocalDeveloperAPI.maxPort,
                onDecrement: {
                    if developerAPI.port > LocalDeveloperAPI.minPort {
                        developerAPI.port = LocalDeveloperAPI.clampedPort(developerAPI.port - 1)
                    }
                },
                onIncrement: {
                    if developerAPI.port < LocalDeveloperAPI.maxPort {
                        developerAPI.port = LocalDeveloperAPI.clampedPort(developerAPI.port + 1)
                    }
                }
            )

            HStack(spacing: 8) {
                CyberStatusChip(
                    text: "127.0.0.1:\(developerAPI.port)",
                    color: developerAPI.isRunning ? CyberPalette.neonMint : CyberPalette.neonSky
                )
                CyberStatusChip(
                    text: "\(developerAPI.requestCount) reqs",
                    color: CyberPalette.auroraCyan
                )
                if let copied = copiedDevAPIItem {
                    CyberStatusChip(text: "Copied \(copied)", color: CyberPalette.neonMint, icon: "checkmark")
                }
                Spacer()
            }

            HStack(spacing: 8) {
                CyberPillButton("Copy Token", icon: "key.fill", accent: CyberPalette.neonSky) {
                    copyDevAPIValue(developerAPI.bearerToken, label: "token")
                }
                CyberPillButton("Copy curl Example", icon: "terminal.fill", accent: CyberPalette.auroraCyan) {
                    let curl = """
                    curl -sS -X POST http://127.0.0.1:\(developerAPI.port)/v1/notify -H "Authorization: Bearer \(developerAPI.bearerToken)" -H "Content-Type: application/json" -d '{"title":"Build finished","subtitle":"All tests passed","symbol":"checkmark.circle.fill"}'
                    """
                    copyDevAPIValue(curl, label: "curl")
                }
                CyberPillButton("Regenerate Token", icon: "arrow.triangle.2.circlepath", accent: CyberPalette.neonAmber) {
                    developerAPI.regenerateToken()
                }
                Spacer()
            }

            if let error = developerAPI.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(CyberPalette.neonCoral)
                    .lineLimit(2)
            }
        }
    }

    private func copyDevAPIValue(_ value: String, label: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(value, forType: .string)
        copiedDevAPIItem = label
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if copiedDevAPIItem == label {
                copiedDevAPIItem = nil
            }
        }
    }
}
