import SwiftUI

/// Free-plan customizable 1..5 consecutive tap action picker shared by Notch Overlay & Menu Bar Pill.
struct MultiTapSettingsCard: View {
    @ObservedObject var multiTap: MultiTapController

    private func label(for taps: Int) -> String {
        switch taps {
        case 1: return "1 Tap"
        case 2: return "2 Taps"
        case 3: return "3 Taps"
        case 4: return "4 Taps"
        default: return "5 Taps"
        }
    }

    private func hint(for taps: Int) -> String {
        switch taps {
        case 1: return "Default: Open Island / Workspace."
        case 2: return "Default: Open compact Mini Settings."
        default: return "Custom slot — map Camera Mirror, Teleprompter, or any utility."
        }
    }

    var body: some View {
        CyberGlassCard(
            title: "Multi-Tap Actions (1–5 Taps)",
            subtitle: "Tap the Notch capsule or Menu Bar Pill 1 to 5 times to trigger custom features.",
            icon: "hand.tap.fill",
            accent: CyberPalette.auroraCyan,
            badge: "FREE",
            interactiveTilt: false
        ) {
            ForEach(MultiTapDetector.supportedRange, id: \.self) { taps in
                CyberMenuPicker(
                    label(for: taps),
                    selection: Binding(
                        get: { multiTap.action(for: taps) },
                        set: { multiTap.setAction($0, for: taps) }
                    ),
                    options: TapAction.allCases.map { action in
                        (value: action, label: action.title)
                    },
                    accent: taps <= 2 ? CyberPalette.auroraCyan : CyberPalette.auroraViolet,
                    subtitle: hint(for: taps)
                )
                if taps < 5 {
                    Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            HStack {
                Text("Zero extra lag: the highest mapped tap fires immediately.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.48))
                Spacer()
                CyberPillButton("Reset Defaults", icon: "arrow.counterclockwise", accent: CyberPalette.neonSky) {
                    multiTap.resetDefaults()
                }
            }
        }
    }
}
