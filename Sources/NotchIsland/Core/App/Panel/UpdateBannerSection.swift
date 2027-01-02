import AppKit
import SwiftUI

struct UpdateBannerSection: View {
    @ObservedObject var updater: UpdateManager
    @State private var showNotes = false

    init(updater: UpdateManager) {
        self.updater = updater
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch updater.phase {
            case .available(let release):
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundStyle(PremiumPalette.sage)
                    Text("Update available: v\(release.version.description)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    if !release.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(showNotes ? "Hide Notes" : "Notes") {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                showNotes.toggle()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                    }
                }
                if showNotes {
                    ScrollView {
                        Text(release.releaseNotes)
                            .font(.system(size: 11))
                            .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.82))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 90)
                }
                HStack(spacing: 8) {
                    if release.canInstallInApp {
                        Button("Download & Install") {
                            updater.downloadAndInstall(release)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(PremiumPalette.sage)
                        .controlSize(.small)
                    }
                    Button("GitHub") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button("Skip") {
                        updater.skipUpdate(release)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                }

            case .downloading(let release, let progress):
                HStack(spacing: 8) {
                    Text("Downloading v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                ProgressView(value: progress)
                    .tint(PremiumPalette.sage)

            case .verifying(let release):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Verifying v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }

            case .installing(let release):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Installing v\(release.version.description)…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                }

            case .readyInFinder(let release, let url):
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(PremiumPalette.sage)
                    Text("v\(release.version.description) verified & saved")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkPrimary)
                    Spacer()
                }
                HStack(spacing: 8) {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PremiumPalette.sage)
                    .controlSize(.small)
                    Spacer()
                    Button("Dismiss") {
                        updater.dismissReadyInFinder()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(PremiumPalette.inkSecondary)
                }

            case .idle, .checking, .upToDate, .error:
                EmptyView()
            }
        }
        .padding(10)
        .background { ObsidianCardSurface(cornerRadius: 14) }
    }
}
