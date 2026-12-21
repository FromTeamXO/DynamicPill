import SwiftUI
import ApplicationServices

@MainActor
final class WelcomeWindow {
    static let shared = WelcomeWindow()
    private var window: NSWindow?

    func show(_ model: ActivityModel) {
        if window == nil {
            let panel = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            panel.title = "Welcome to Dynamic Pill"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.isReleasedWhenClosed = false
            let view = WelcomeView(model: model, receipts: model.receipts, media: model.media) { [weak panel] in
                UserDefaults.standard.set(true, forKey: "welcomeCompleted")
                panel?.close()
            }
            let host = NSHostingView(rootView: view)
            host.safeAreaRegions = []
            panel.contentView = host
            panel.setContentSize(host.fittingSize)
            panel.center()
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct WelcomeView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var media: MediaRemoteController
    let finish: () -> Void
    @AppStorage("allowMusicAutomation") private var music = false
    @AppStorage("allowPlaybackAnalysis") private var audio = false
    @State private var trusted = AXIsProcessTrusted()
    @State private var requested = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
                   let icon = NSImage(contentsOf: url) {
                    Image(nsImage: icon).resizable().frame(width: 39, height: 39)
                    Divider().frame(height: 16)
                }
                Image(systemName: "waveform").foregroundStyle(.mint)
                Divider().frame(height: 16)
                Label("12:45", systemImage: "timer").foregroundStyle(.orange)
                Divider().frame(height: 16)
                AirDropMark()
            }
            .font(.system(size: 16, weight: .semibold).monospacedDigit())
            .padding(.horizontal, 17).frame(height: 40)
            .background(.black.opacity(0.83), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.2)))
            .shadow(color: .cyan.opacity(0.24), radius: 24)
            .scaleEffect(appeared || reduceMotion ? 1 : 0.85)
            .accessibilityHidden(true)
            VStack(spacing: 7) {
                Text("Welcome to Dynamic Pill").font(.system(size: 28, weight: .bold))
                Text("Hover for the track title. Click the pill for controls.")
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                row("music.note", .pink, "Apple Music", music && media.musicAccessDenied
                    ? "Allow Music in Privacy & Security → Automation."
                    : "Read artwork and control playback when Music is open.") {
                    if music && media.musicAccessDenied {
                        Button("Settings") { media.openAutomationSettings() }
                    }
                    choice("Apple Music", $music)
                        .onChange(of: music) { _, value in media.automationChanged(enabled: value) }
                }
                Divider()
                row("safari", .blue, "Safari playback", safariDetail) {
                    if media.safariStatus == -1743 {
                        Button("Settings") { media.openAutomationSettings() }
                    }
                    Button(media.requestingSafari ? "Waiting…" : media.safariStatus == nil ? "Request" : "Check") {
                        media.requestSafariAccess()
                    }.disabled(media.requestingSafari)
                }
                Divider()
                if #available(macOS 14.2, *) {
                    row("waveform", .mint, "Audio-reactive bars", "Analyze all system playback locally, including calls. No mic.") {
                        choice("Audio-reactive bars", $audio)
                    }
                    Divider()
                }
                row("timer", .orange, "Clock controls", "Use Accessibility to pause, resume or reset timers.") {
                    if trusted {
                        Label("Allowed", systemImage: "checkmark").foregroundStyle(.mint)
                    } else {
                        Button(requested ? "Settings" : "Request") {
                            if requested {
                                model.clockControls.openAccessibilitySettings()
                            } else {
                                requested = true
                                trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                            }
                        }
                    }
                }
                Divider()
                row("airdrop", .cyan, "Incoming AirDrops", receipts.unavailable
                    ? "Allow Downloads in Privacy & Security → Files & Folders."
                    : "Check new files in Downloads for AirDrop metadata.") {
                    choice("Incoming AirDrops", Binding(get: { receipts.enabled }, set: { receipts.setEnabled($0) }))
                }
                Divider()
                row("battery.75percent", .green, "Always show battery percentage", "Show the charge level even when idle and unplugged.") {
                    choice("Always show battery percentage", Binding(get: { model.alwaysShowBattery }, set: { model.setIdleBattery($0) }))
                }
            }
            .padding(.horizontal, 16)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.09)))
            Text("All permissions are optional. macOS may ask when a feature first runs.\nChange these choices anytime in the pill’s ••• menu.")
                .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(action: finish) {
                Text("Continue to menu bar").font(.headline)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .foregroundStyle(.black).background(.mint.gradient, in: Capsule())
            }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 26).padding(.top, 36).padding(.bottom, 24)
        .frame(width: 536)
        .background(RadialGradient(colors: [Color(red: 0.09, green: 0.27, blue: 0.31),
            Color(red: 0.075, green: 0.085, blue: 0.115)], center: .top, startRadius: 0, endRadius: 310))
        .onAppear { withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { appeared = true } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            trusted = AXIsProcessTrusted()
        }
    }

    private var safariDetail: String {
        switch media.safariStatus {
        case 0: return "Automation allowed. Safari also needs JavaScript from Apple Events."
        case -1743: return "macOS denied Safari access. Check Automation settings."
        case -600: return "Open Safari, then click Check."
        case nil: return "Open Safari and request access to control the active video tab."
        case let status?: return "Safari access check failed (\(status)). Reopen Safari and retry."
        }
    }

    private func choice(_ label: String, _ binding: Binding<Bool>) -> some View {
        Toggle(label, isOn: binding).labelsHidden().toggleStyle(.switch).tint(.mint)
    }

    private func row<Control: View>(_ symbol: String, _ color: Color, _ title: String,
                                    _ detail: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 11) {
            Group {
                if symbol == "airdrop" { AirDropMark() }
                else { Image(systemName: symbol).font(.system(size: 16, weight: .medium)) }
            }
                .foregroundStyle(color).frame(width: 32, height: 32)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            control()
        }.padding(.vertical, 10)
    }
}
