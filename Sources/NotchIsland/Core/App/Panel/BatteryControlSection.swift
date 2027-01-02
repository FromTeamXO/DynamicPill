import SwiftUI

struct BatteryControlSection: View {
    @ObservedObject var battery: BatteryMonitor

    private var visibleModes: [EnergyMode] {
        battery.supportsHighPower ? EnergyMode.allCases : [.automatic, .lowPower]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Battery").font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if battery.isSwitchingEnergyMode {
                    ProgressView().controlSize(.small)
                }
                Text("\(battery.percentage)%")
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.84))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Power Source: \(battery.powerSourceLabel)")
                Text(battery.chargeStatusLabel)
            }
            .font(.system(size: 11.5))
            .foregroundStyle(PremiumPalette.inkSecondary)

            Divider().overlay(PremiumPalette.cardStroke)

            VStack(alignment: .leading, spacing: 6) {
                Text("Energy Mode")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.inkSecondary)

                ForEach(visibleModes, id: \.self) { mode in
                    let active = battery.energyMode == mode
                    Button {
                        battery.setEnergyMode(mode)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(active ? PremiumPalette.obsidianBottom : PremiumPalette.inkPrimary)
                                .frame(width: 24, height: 24)
                                .background(active ? PremiumPalette.pearl : PremiumPalette.cardElevated, in: Circle())
                                .overlay(Circle().strokeBorder(active ? Color.clear : PremiumPalette.cardStroke, lineWidth: 0.55))
                            Text(mode.title)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? PremiumPalette.inkPrimary : PremiumPalette.inkPrimary.opacity(0.80))
                            Spacer()
                            if active {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(PremiumPalette.pearl)
                            }
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .disabled(battery.isSwitchingEnergyMode)
                }
            }

            if let error = battery.energyModeError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().overlay(PremiumPalette.cardStroke)

            if battery.significantEnergyApps.isEmpty {
                Text("No Apps Using Significant Energy")
                    .font(.system(size: 11.5))
                    .foregroundStyle(PremiumPalette.inkTertiary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Using Significant Energy")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    ForEach(battery.significantEnergyApps) { app in
                        HStack {
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text("\(Int(app.cpuPercent.rounded()))% CPU")
                                .monospacedDigit()
                                .foregroundStyle(PremiumPalette.inkSecondary)
                        }
                        .font(.system(size: 11.5))
                    }
                }
            }

            Button {
                battery.openBatterySettings()
            } label: {
                HStack {
                    Text("Battery Settings…")
                    Spacer()
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkTertiary)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.9))
                .padding(.top, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
        .padding(12)
        .background { ObsidianCardSurface(cornerRadius: 18) }
    }
}
