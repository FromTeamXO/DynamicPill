import AppKit
import SwiftUI

struct SettingsUtilitiesPane: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var m3: WorkspaceM3Settings
    @ObservedObject var meetingKit: MeetingSurvivalController
    @ObservedObject var snippets: SnippetsAndLauncherStore
    @ObservedObject var teleprompter: TeleprompterController
    @ObservedObject var focusTimer: FocusTimerController
    @ObservedObject var shortcuts: ShortcutsRunner
    @ObservedObject var cleaningLock: KeyboardCleaningLock
    @ObservedObject var calendar: CalendarUpcomingController
    @ObservedObject var cameraMirror: CameraMirrorController
    @ObservedObject var windowSnapper: WindowSnapper
    @ObservedObject var aiUsage: AIUsageTracker
    @ObservedObject var developerAPI: LocalDeveloperAPI
    @ObservedObject var reminders: RemindersController
    @ObservedObject var keystrokeHUD: KeystrokeHUDController
    @ObservedObject var terminal: NotchTerminalController
    @ObservedObject var cameraGuard: CameraGuardController
    @ObservedObject var idleAnimation: IdleNotchAnimationStore
    @ObservedObject var menuBarSeparator: MenuBarSeparatorController
    @ObservedObject var systemPulse: SystemPulseController
    @ObservedObject var screenCapture: ScreenCaptureController
    @ObservedObject var quietHours: FocusQuietHoursController
    @ObservedObject var windowDragSnap: WindowDragSnapMonitor
    @ObservedObject var haptics: HapticFeedbackManager

    @State private var newTitle = ""
    @State private var newTrigger = ""
    @State private var newBody = ""
    @State var copiedDevAPIItem: String?
    @State var showAIProviderForm = false
    @State var editingAIProviderID: UUID?
    @State var aiFormName = ""
    @State var aiFormSymbol = "cpu.fill"
    @State var aiFormLogFolder = ""
    @State var aiFormManualInput = ""
    @State var aiFormManualOutput = ""
    @State var aiFormManualNote = ""

    init(model: ActivityModel) {
        self.model = model
        self.m3 = model.m3
        self.meetingKit = model.meetingKit
        self.snippets = model.snippets
        self.teleprompter = model.teleprompter
        self.focusTimer = model.focusTimer
        self.shortcuts = model.shortcuts
        self.cleaningLock = model.cleaningLock
        self.calendar = model.calendar
        self.cameraMirror = model.cameraMirror
        self.windowSnapper = model.windowSnapper
        self.aiUsage = model.aiUsage
        self.developerAPI = model.developerAPI
        self.reminders = model.reminders
        self.keystrokeHUD = model.keystrokeHUD
        self.terminal = model.terminal
        self.cameraGuard = model.cameraGuard
        self.idleAnimation = model.idleAnimation
        self.menuBarSeparator = model.menuBarSeparator
        self.systemPulse = model.systemPulse
        self.screenCapture = model.screenCapture
        self.quietHours = model.quietHours
        self.windowDragSnap = model.windowDragSnap
        self.haptics = model.haptics
    }

    var body: some View {
        CyberHeroBanner(
            icon: "wand.and.stars",
            title: "Utilities",
            subtitle: "Clipboard OCR, screenshots, downloads, alerts, snippets, and pinned apps.",
            accent: CyberPalette.auroraPink,
            secondaryAccent: CyberPalette.auroraViolet,
            badge: "PRIVACY-FIRST"
        )

        CyberGlassCard(
            title: "Shelf, Capture & Alerts",
            icon: "tray.and.arrow.down.fill",
            accent: CyberPalette.auroraCyan,
            interactiveTilt: false
        ) {
            CyberToggleRow(
                icon: "doc.text.viewfinder",
                title: "Clipboard History + Vision OCR (memory only)",
                subtitle: "Password-manager entries are excluded automatically; never saved to disk.",
                accent: CyberPalette.auroraViolet,
                isOn: Binding(
                    get: { m3.clipboardHistoryEnabled },
                    set: { m3.setClipboardHistoryEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "camera.viewfinder",
                title: "Screenshot Auto-Stage",
                subtitle: "Drop newly captured screenshots straight into the File Shelf.",
                accent: CyberPalette.auroraCyan,
                isOn: Binding(
                    get: { m3.screenshotAutoStageEnabled },
                    set: { m3.setScreenshotAutoStageEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "arrow.down.circle.fill",
                title: "Download Finished Alerts",
                subtitle: "Notify with a 1-tap Reveal in Finder chip when downloads complete.",
                accent: CyberPalette.neonMint,
                isOn: Binding(
                    get: { m3.downloadAlertsEnabled },
                    set: { m3.setDownloadAlertsEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "externaldrive.fill",
                title: "USB / DMG Mount Alerts",
                subtitle: "Show a 1-tap Eject chip when external drives or disk images mount.",
                accent: CyberPalette.neonSky,
                isOn: Binding(
                    get: { m3.usbMountAlertsEnabled },
                    set: { m3.setUSBMountAlertsEnabled($0) }
                )
            )
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
            CyberToggleRow(
                icon: "mic.fill",
                title: "Meeting Kit (Camera/Mic dot & Mute, 0 purple dot)",
                subtitle: "Ignores system daemons; mutes default input cleanly via CoreAudio.",
                accent: CyberPalette.neonAmber,
                isOn: Binding(
                    get: { m3.meetingKitEnabled },
                    set: { m3.setMeetingKitEnabled($0) }
                )
            )
        }

        CyberGlassCard(
            title: "Quick Tools",
            icon: "eyedropper",
            accent: CyberPalette.auroraPink
        ) {
            HStack(spacing: 10) {
                CyberPillButton("Pick Color (#HEX)", icon: "eyedropper", accent: CyberPalette.auroraCyan, style: .primary) {
                    model.pickColor()
                }
                CyberPillButton(
                    meetingKit.isMicMuted ? "Unmute Microphones" : "Mute All Microphones",
                    icon: meetingKit.isMicMuted ? "mic.fill" : "mic.slash.fill",
                    accent: meetingKit.isMicMuted ? CyberPalette.neonCoral : CyberPalette.neonAmber,
                    style: .glass
                ) {
                    _ = meetingKit.toggleMicMute()
                }
                Spacer()
            }
        }

        CyberGlassCard(
            title: "Text Snippets",
            subtitle: "Reusable text pasted straight to your clipboard in one click.",
            icon: "text.quote",
            accent: CyberPalette.neonMint
        ) {
            if snippets.snippets.isEmpty {
                Text("No snippets saved yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                ForEach(snippets.snippets) { snippet in
                    snippetRow(snippet)
                }
            }

            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Title", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                    TextField("Trigger (e.g. /sig)", text: $newTrigger)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 150)
                }
                TextField("Snippet text…", text: $newBody)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    let canAdd = !newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && !newBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    CyberPillButton("Add Snippet", icon: "plus", accent: CyberPalette.neonMint, style: canAdd ? .primary : .glass) {
                        guard canAdd, snippets.addSnippet(title: newTitle, trigger: newTrigger, body: newBody) != nil else { return }
                        newTitle = ""
                        newTrigger = ""
                        newBody = ""
                    }
                    .disabled(!canAdd)
                    .opacity(canAdd ? 1.0 : 0.45)
                }
            }
        }

        CyberGlassCard(
            title: "Pinned Apps",
            subtitle: "Opens in 1 tap from the Notch Apps Hub →",
            icon: "app.badge.fill",
            accent: CyberPalette.auroraViolet
        ) {
            if snippets.pinnedApps.isEmpty {
                Text("Pin your favorite apps here so they splash out beside the notch in one click.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.54))
            } else {
                ForEach(snippets.pinnedApps) { app in
                    pinnedAppRow(app)
                }
            }
            HStack {
                Text("Opens in 1 tap from the Notch Apps Hub →")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.52))
                Spacer()
                CyberPillButton("Add App…", icon: "plus.app.fill", accent: CyberPalette.auroraViolet, style: .primary) {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    panel.canChooseFiles = true
                    panel.allowedContentTypes = [.applicationBundle]
                    panel.directoryURL = URL(fileURLWithPath: "/Applications")
                    if panel.runModal() == .OK, let url = panel.url {
                        _ = snippets.addApp(url: url)
                    }
                }
            }
        }

        teleprompterCard
        focusStudioCard
        shortcutsCard
        cleaningLockCard
        calendarCard
        cameraMirrorCard
        windowSnappingCard
        aiUsageCard
        developerAPICard
        remindersCard
        keystrokeHUDCard
        terminalCard
        cameraGuardCard
        idleAnimationCard
        menuBarHideCard
        systemPulseCard
        screenCaptureCard
        quietHoursCard
        hapticsAndAlertsCard
    }

    func utilityStepperRow(
        label: String,
        valueText: String,
        accent: Color,
        canDecrement: Bool,
        canIncrement: Bool,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.90))
                .frame(width: 140, alignment: .leading)

            Spacer()

            Button(action: onDecrement) {
                Image(systemName: "minus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(canDecrement ? Color.white.opacity(0.90) : Color.white.opacity(0.30))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(canDecrement ? 0.08 : 0.03), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(canDecrement ? 0.16 : 0.07), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .disabled(!canDecrement)
            .accessibilityLabel("Decrease \(label)")

            CyberStatusChip(text: valueText, color: accent)
                .frame(minWidth: 68)

            Button(action: onIncrement) {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(canIncrement ? Color.white.opacity(0.90) : Color.white.opacity(0.30))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(canIncrement ? 0.08 : 0.03), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(canIncrement ? 0.16 : 0.07), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .disabled(!canIncrement)
            .accessibilityLabel("Increase \(label)")
        }
    }

    private func snippetRow(_ snippet: TextSnippet) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(snippet.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                    if !snippet.trigger.isEmpty {
                        CyberStatusChip(text: snippet.trigger, color: CyberPalette.neonMint)
                    }
                }
                Text(snippet.body)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.56))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            CyberPillButton("Paste", icon: "doc.on.clipboard", accent: CyberPalette.neonMint) {
                _ = snippets.pasteSnippet(snippet)
            }
            Button {
                snippets.removeSnippet(id: snippet.id)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .foregroundStyle(CyberPalette.neonCoral.opacity(0.75))
            .accessibilityLabel("Delete \(snippet.title)")
        }
        .padding(.vertical, 3)
    }

    private func pinnedAppRow(_ app: PinnedApp) -> some View {
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        return HStack(spacing: 10) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                Text(app.bundleID.isEmpty ? app.path : app.bundleID)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.52))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            CyberPillButton("Open", icon: "arrow.up.forward.app", accent: CyberPalette.auroraCyan) {
                snippets.openApp(app)
            }
            CyberPillButton("Remove", accent: CyberPalette.neonCoral, style: .destructive) {
                snippets.removeApp(id: app.id)
            }
        }
        .padding(.vertical, 2)
    }
}
