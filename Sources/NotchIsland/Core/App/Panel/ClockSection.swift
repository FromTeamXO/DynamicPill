import SwiftUI

struct ClockSection: View {
    @ObservedObject var clock: ClockActivity
    @ObservedObject var controls: ClockControls

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: clock.current?.stopwatch == true ? "stopwatch.fill" : "timer")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(PremiumPalette.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(clock.current?.text ?? "No active timer")
                        .font(.system(size: 18, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Text(statusSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                Spacer()
                if let current = clock.current, !current.stopwatch {
                    Button(current.paused ? "Resume" : "Pause") {
                        controls.perform(current.paused ? .resume : .pause, clock: clock)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PremiumPalette.amber)
                    .controlSize(.small)
                    .disabled(controls.busy)

                    Button("Reset") {
                        controls.perform(.reset, clock: clock)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controls.busy)
                }
            }

            HStack(spacing: 8) {
                ForEach([5, 15, 25], id: \.self) { mins in
                    Button("\(mins)m") {
                        controls.perform(.start(mins), clock: clock)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controls.busy)
                    .accessibilityLabel("Start \(mins)-minute timer")
                }
                Spacer()
                Button("Open Clock") {
                    controls.openClockApp()
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }

            if let message = controls.message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.amber.opacity(0.9))
            }
            if controls.needsAccessibility {
                Button("Allow Accessibility for Clock controls…") {
                    controls.openAccessibilitySettings()
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }
        }
    }

    private var statusSubtitle: String {
        guard let current = clock.current else { return "Start a quick timer using Apple Clock" }
        if current.stopwatch { return "Stopwatch running" }
        return current.paused ? "Paused" : "Running"
    }
}
