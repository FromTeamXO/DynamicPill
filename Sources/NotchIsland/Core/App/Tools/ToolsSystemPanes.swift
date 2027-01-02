import ApplicationServices
import SwiftUI

// MARK: - 13. System Pulse Telemetry

struct SystemPulseToolPane: View {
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

struct KeystrokeHUDToolPane: View {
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

struct TerminalToolPane: View {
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
