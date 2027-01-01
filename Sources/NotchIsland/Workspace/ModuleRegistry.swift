import AppKit
import Foundation

public struct WorkspaceModuleDescriptor: Identifiable, Equatable, Sendable {
    public let id: WorkspaceModuleID
    public let title: String
    public let symbol: String
    public let isEnabled: Bool
    public let isActive: Bool
    public let isAvailable: Bool
    public let unavailableReason: String?
    public let compactSummary: String?

    public init(
        id: WorkspaceModuleID,
        title: String,
        symbol: String,
        isEnabled: Bool,
        isActive: Bool,
        isAvailable: Bool = true,
        unavailableReason: String? = nil,
        compactSummary: String? = nil
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.isEnabled = isEnabled
        self.isActive = isActive
        self.isAvailable = isAvailable
        self.unavailableReason = unavailableReason
        self.compactSummary = compactSummary
    }
}

@MainActor
public struct WorkspaceAction: Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let moduleID: WorkspaceModuleID?
    public let keywords: [String]
    public let systemImage: String
    public let isEnabled: Bool
    public let disabledReason: String?
    public let handler: @MainActor () -> Void

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        moduleID: WorkspaceModuleID? = nil,
        keywords: [String] = [],
        systemImage: String,
        isEnabled: Bool = true,
        disabledReason: String? = nil,
        handler: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.moduleID = moduleID
        self.keywords = keywords
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.disabledReason = disabledReason
        self.handler = handler
    }

    public func matches(query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let terms = trimmed.split(separator: " ").map(String.init)
        let haystack = ([title, subtitle ?? "", moduleID?.title ?? ""] + keywords)
            .joined(separator: " ")
            .lowercased()
        return terms.allSatisfy { haystack.contains($0) }
    }
}

@MainActor
enum WorkspaceActionRegistry {
    struct HostCallbacks {
        var openPanel: () -> Void
        var openTab: (ActivityTab) -> Void
        var openSettings: () -> Void
        var openBattery: () -> Void

        init(
            openPanel: @escaping () -> Void = {},
            openTab: @escaping (ActivityTab) -> Void = { _ in },
            openSettings: @escaping () -> Void = {},
            openBattery: @escaping () -> Void = {}
        ) {
            self.openPanel = openPanel
            self.openTab = openTab
            self.openSettings = openSettings
            self.openBattery = openBattery
        }
    }

    static func activeModules(for model: ActivityModel) -> Set<WorkspaceModuleID> {
        var active = Set<WorkspaceModuleID>()
        if model.media.state.isPlaying && model.media.state.hasMedia {
            active.insert(.music)
        }
        if model.lyrics.isPanelOpen {
            active.insert(.lyrics)
        }
        if model.airDrop.status != nil || model.receipts.latest != nil || !model.tray.items.isEmpty {
            active.insert(.fileTray)
        }
        if model.battery.hasBattery && (model.battery.onExternalPower || model.battery.percentage <= 20) {
            active.insert(.power)
        }
        if model.clock.current != nil {
            active.insert(.clock)
        }
        if model.hud.activeHUD != nil {
            active.insert(.systemHUD)
        }
        return active
    }

    static func descriptors(for model: ActivityModel) -> [WorkspaceModuleDescriptor] {
        let active = activeModules(for: model)
        return model.workspace.fixedOrder.map { id in
            let isEnabled = model.workspace.isEnabled(id)
            let isActive = active.contains(id)
            let summary: String?
            var available = true
            var unavailableReason: String?

            switch id {
            case .music:
                summary = model.media.state.hasMedia ? model.media.state.title : nil
            case .lyrics:
                summary = model.lyrics.isPanelOpen ? "Open" : nil
                if !model.lyricsEnabled {
                    available = false
                    unavailableReason = "Lyrics disabled in settings"
                }
            case .fileTray:
                let count = model.tray.items.count
                summary = count > 0 ? "\(count) item\(count == 1 ? "" : "s")" : nil
            case .power:
                summary = model.battery.hasBattery ? "\(model.battery.percentage)%" : nil
                if !model.battery.hasBattery {
                    available = false
                    unavailableReason = "No battery detected"
                }
            case .clock:
                summary = model.clock.current?.text
            case .systemHUD:
                summary = nil
            }

            return WorkspaceModuleDescriptor(
                id: id,
                title: id.title,
                symbol: id.symbol,
                isEnabled: isEnabled,
                isActive: isActive,
                isAvailable: available,
                unavailableReason: unavailableReason,
                compactSummary: summary
            )
        }
    }

    static func actions(
        for model: ActivityModel,
        host: HostCallbacks
    ) -> [WorkspaceAction] {
        var list: [WorkspaceAction] = []

        // Navigation & Settings
        list.append(WorkspaceAction(
            id: "nav.openMusic",
            title: "Open Music",
            subtitle: "Show media controls in the workspace",
            moduleID: .music,
            keywords: ["tab", "player", "now playing"],
            systemImage: "music.note",
            isEnabled: model.workspace.isEnabled(.music),
            disabledReason: "Music module is disabled",
            handler: { host.openTab(.music) }
        ))
        list.append(WorkspaceAction(
            id: "nav.openFileShelf",
            title: "Open File Shelf",
            subtitle: "View dropped files and AirDrop",
            moduleID: .fileTray,
            keywords: ["tab", "tray", "drop", "files"],
            systemImage: "tray.and.arrow.down",
            isEnabled: model.workspace.isEnabled(.fileTray),
            disabledReason: "File Shelf module is disabled",
            handler: { host.openTab(.fileTray) }
        ))
        list.append(WorkspaceAction(
            id: "nav.openClock",
            title: "Open Clock & Timer",
            subtitle: "View and control Apple Clock timers",
            moduleID: .clock,
            keywords: ["tab", "timer", "stopwatch", "pomodoro"],
            systemImage: "timer",
            isEnabled: model.workspace.isEnabled(.clock),
            disabledReason: "Clock module is disabled",
            handler: { host.openTab(.clock) }
        ))
        list.append(WorkspaceAction(
            id: "tools.open",
            title: "Open Tools",
            subtitle: "Focus studio, scratchpad, teleprompter, shortcuts, and lock",
            keywords: ["tab", "tools", "focus", "notes", "prompter", "shortcuts", "lock"],
            systemImage: "square.grid.2x2",
            handler: { host.openTab(.tools) }
        ))
        list.append(WorkspaceAction(
            id: "teleprompter.toggle",
            title: model.teleprompter.isVisible ? "Hide Teleprompter" : "Toggle Teleprompter",
            subtitle: "Below-camera scrolling script overlay",
            keywords: ["teleprompter", "script", "camera", "scroll", "stealth"],
            systemImage: "text.bubble",
            handler: { model.teleprompter.toggleVisibility() }
        ))
        list.append(WorkspaceAction(
            id: "focus.start25",
            title: "Start 25m Focus",
            subtitle: "Begin a 25-minute Focus Studio session",
            keywords: ["focus", "pomodoro", "timer", "25m", "deep work"],
            systemImage: "timer",
            handler: { model.focusTimer.startPreset(.focus25) }
        ))
        list.append(WorkspaceAction(
            id: "focus.start5",
            title: "Start 5m Break",
            subtitle: "Begin a 5-minute short break",
            keywords: ["focus", "break", "timer", "5m", "rest"],
            systemImage: "cup.and.saucer",
            handler: { model.focusTimer.startPreset(.shortBreak5) }
        ))
        list.append(WorkspaceAction(
            id: "focus.toggle",
            title: model.focusTimer.isRunning ? "Pause Focus Timer" : "Pause / Resume Focus Timer",
            subtitle: model.focusTimer.isRunning ? "Pause active \(model.focusTimer.mode.title)" : "Resume Focus Studio timer",
            keywords: ["focus", "timer", "pause", "resume", "toggle"],
            systemImage: model.focusTimer.isRunning ? "pause.fill" : "play.fill",
            isEnabled: model.focusTimer.isRunning || model.focusTimer.remainingSeconds > 0,
            disabledReason: "No active focus timer to resume",
            handler: { model.focusTimer.togglePlayPause() }
        ))
        list.append(WorkspaceAction(
            id: "scratchpad.open",
            title: "Open Scratchpad",
            subtitle: "Quick persistent notes inside Tools",
            keywords: ["scratchpad", "notes", "memo", "text", "tools"],
            systemImage: "note.text",
            handler: { host.openTab(.tools) }
        ))
        list.append(WorkspaceAction(
            id: "shortcuts.refresh",
            title: "Refresh Apple Shortcuts",
            subtitle: "Reload available shortcuts from /usr/bin/shortcuts",
            keywords: ["shortcuts", "automation", "refresh", "reload"],
            systemImage: "arrow.clockwise",
            handler: { Task { await model.shortcuts.refresh() } }
        ))
        let firstPinnedShortcut = model.shortcuts.pinnedShortcuts.first
        list.append(WorkspaceAction(
            id: "shortcuts.runFirstPinned",
            title: firstPinnedShortcut.map { "Run Pinned Shortcut: \($0)" } ?? "Run Pinned Shortcut",
            subtitle: firstPinnedShortcut.map { "Execute \"\($0)\" via Apple Shortcuts" } ?? "Pin a shortcut in Tools or Settings",
            keywords: ["shortcuts", "run", "pinned", "automation"],
            systemImage: "bolt.fill",
            isEnabled: firstPinnedShortcut != nil,
            disabledReason: "No shortcuts pinned",
            handler: {
                guard let name = model.shortcuts.pinnedShortcuts.first else { return }
                Task { await model.shortcuts.run(name) }
            }
        ))
        list.append(WorkspaceAction(
            id: "lock.start",
            title: "Start Keyboard Cleaning Lock",
            subtitle: "Temporarily lock keys for cleaning (\(model.cleaningLock.defaultDuration)s · ⌘⎋ unlocks)",
            keywords: ["lock", "keyboard", "cleaning", "wipe"],
            systemImage: "keyboard.badge.ellipsis",
            handler: { _ = model.cleaningLock.start() }
        ))
        list.append(WorkspaceAction(
            id: "mirror.toggle",
            title: model.cameraMirror.isOpen ? "Close Camera Mirror" : "Toggle Camera Mirror",
            subtitle: "Quick mirrored camera check below the notch",
            keywords: ["camera", "mirror", "webcam", "pre-call", "video"],
            systemImage: model.cameraMirror.isOpen ? "video.slash" : "video.fill",
            handler: { model.cameraMirror.toggle() }
        ))
        list.append(WorkspaceAction(
            id: "calendar.refresh",
            title: "Refresh Upcoming Meetings",
            subtitle: "Reload next 24h Calendar events",
            keywords: ["calendar", "meetings", "up next", "refresh"],
            systemImage: "calendar",
            isEnabled: model.calendar.isEnabled,
            disabledReason: "Enable Calendar Up Next in Tools or Settings",
            handler: { model.calendar.refresh() }
        ))
        let nextMeeting = model.calendar.nextEvent
        let hasMeetingLink = nextMeeting?.meetingURL != nil
        list.append(WorkspaceAction(
            id: "calendar.joinNext",
            title: hasMeetingLink ? "Join Next Meeting: \(nextMeeting?.title ?? "")" : "Join Next Meeting",
            subtitle: hasMeetingLink ? (nextMeeting?.meetingProvider ?? "Open meeting link") : "No upcoming meeting link",
            keywords: ["calendar", "meeting", "join", "zoom", "meet", "teams", "facetime"],
            systemImage: "video.badge.checkmark",
            isEnabled: hasMeetingLink,
            disabledReason: "No upcoming meeting link",
            handler: {
                guard let event = model.calendar.nextEvent else { return }
                model.calendar.join(event)
            }
        ))
        list.append(WorkspaceAction(
            id: "snap.left",
            title: "Snap Window Left Half",
            subtitle: "Move focused window to left half of display",
            keywords: ["snap", "window", "tile", "left", "half"],
            systemImage: WindowSnapZone.leftHalf.symbol,
            handler: { _ = model.windowSnapper.snapFrontmostWindow(to: .leftHalf) }
        ))
        list.append(WorkspaceAction(
            id: "snap.right",
            title: "Snap Window Right Half",
            subtitle: "Move focused window to right half of display",
            keywords: ["snap", "window", "tile", "right", "half"],
            systemImage: WindowSnapZone.rightHalf.symbol,
            handler: { _ = model.windowSnapper.snapFrontmostWindow(to: .rightHalf) }
        ))
        list.append(WorkspaceAction(
            id: "snap.max",
            title: "Maximize Window",
            subtitle: "Fill the display visible frame",
            keywords: ["snap", "window", "maximize", "full"],
            systemImage: WindowSnapZone.maximize.symbol,
            handler: { _ = model.windowSnapper.snapFrontmostWindow(to: .maximize) }
        ))
        list.append(WorkspaceAction(
            id: "snap.center",
            title: "Center Window (70%)",
            subtitle: "Center focused window at 70% × 80%",
            keywords: ["snap", "window", "center", "focus"],
            systemImage: WindowSnapZone.center70.symbol,
            handler: { _ = model.windowSnapper.snapFrontmostWindow(to: .center70) }
        ))
        list.append(WorkspaceAction(
            id: "ai.refresh",
            title: "Refresh AI Usage (Local Logs)",
            subtitle: "Scan local Claude Code & Codex JSONL logs",
            keywords: ["ai", "usage", "tokens", "claude", "codex", "cursor", "copilot"],
            systemImage: "sparkles",
            handler: { Task { await model.aiUsage.refresh() } }
        ))
        list.append(WorkspaceAction(
            id: "devapi.toggle",
            title: model.developerAPI.isEnabled ? "Disable Local Developer API" : "Enable Local Developer API",
            subtitle: "Loopback 127.0.0.1:\(model.developerAPI.port) (off by default)",
            keywords: ["api", "developer", "localhost", "webhook", "notify", "curl"],
            systemImage: "chevron.left.forwardslash.chevron.right",
            handler: { model.developerAPI.setEnabled(!model.developerAPI.isEnabled) }
        ))
        list.append(WorkspaceAction(
            id: "reminders.refresh",
            title: "Refresh Reminders",
            subtitle: "Reload due and undated Apple Reminders",
            keywords: ["reminders", "tasks", "todo", "refresh"],
            systemImage: "checklist",
            isEnabled: model.reminders.isEnabled,
            disabledReason: "Enable Reminders in Tools or Settings",
            handler: { model.reminders.refresh() }
        ))
        list.append(WorkspaceAction(
            id: "keystrokeHUD.toggle",
            title: model.keystrokeHUD.isEnabled ? "Disable Keystroke HUD" : "Toggle Keystroke HUD",
            subtitle: "On-screen keycaps for demos (off by default)",
            keywords: ["keystroke", "keys", "hud", "demo", "screencast"],
            systemImage: "keyboard",
            handler: { model.keystrokeHUD.setEnabled(!model.keystrokeHUD.isEnabled) }
        ))
        list.append(WorkspaceAction(
            id: "terminal.open",
            title: "Open Notch Terminal",
            subtitle: "Interactive shell inside Tools",
            keywords: ["terminal", "shell", "pty", "zsh", "cli", "tools"],
            systemImage: "terminal",
            handler: { host.openTab(.tools) }
        ))
        list.append(WorkspaceAction(
            id: "cameraGuard.toggle",
            title: model.cameraGuard.isEnabled ? "Disable Camera Guard" : "Toggle Camera Guard",
            subtitle: "Alert and log camera activation events",
            keywords: ["camera", "guard", "privacy", "webcam", "alert"],
            systemImage: "video.badge.exclamationmark",
            handler: { model.cameraGuard.setEnabled(!model.cameraGuard.isEnabled) }
        ))
        list.append(WorkspaceAction(
            id: "idle.reset",
            title: "Reset Idle Notch Animation",
            subtitle: "Restore default Calm Dot animation",
            keywords: ["idle", "animation", "lottie", "reset", "notch"],
            systemImage: "sparkles",
            handler: { model.idleAnimation.reset() }
        ))
        list.append(WorkspaceAction(
            id: "menubar.toggleHide",
            title: model.menuBarSeparator.iconsHidden ? "Show Hidden Menu-Bar Icons" : "Toggle Hidden Menu-Bar Icons",
            subtitle: "Collapse or expand icons left of the divider",
            keywords: ["menu bar", "hide", "show", "icons", "bartender", "separator"],
            systemImage: model.menuBarSeparator.iconsHidden ? "chevron.right" : "chevron.left",
            isEnabled: model.menuBarSeparator.isEnabled,
            disabledReason: "Enable Menu Bar Hide in Tools or Settings",
            handler: { model.menuBarSeparator.toggleHidden() }
        ))
        list.append(WorkspaceAction(
            id: "capture.selection",
            title: "Capture Selection to Clipboard + Shelf",
            subtitle: "Interactive region screenshot",
            keywords: ["capture", "screenshot", "selection", "region", "clipboard", "shelf"],
            systemImage: ScreenCaptureMode.selection.symbol,
            handler: { Task { _ = await model.screenCapture.capture(mode: .selection, tray: model.tray) } }
        ))
        list.append(WorkspaceAction(
            id: "capture.window",
            title: "Capture Window to Clipboard + Shelf",
            subtitle: "Pick a window to capture",
            keywords: ["capture", "screenshot", "window", "clipboard", "shelf"],
            systemImage: ScreenCaptureMode.window.symbol,
            handler: { Task { _ = await model.screenCapture.capture(mode: .window, tray: model.tray) } }
        ))
        list.append(WorkspaceAction(
            id: "capture.fullScreen",
            title: "Capture Full Screen to Clipboard + Shelf",
            subtitle: "Capture the full display",
            keywords: ["capture", "screenshot", "full screen", "display", "clipboard", "shelf"],
            systemImage: ScreenCaptureMode.fullScreen.symbol,
            handler: { Task { _ = await model.screenCapture.capture(mode: .fullScreen, tray: model.tray) } }
        ))
        list.append(WorkspaceAction(
            id: "pulse.open",
            title: "Open System Pulse",
            subtitle: "Live CPU, memory, and network stats inside Tools",
            keywords: ["pulse", "cpu", "ram", "memory", "network", "stats", "tools"],
            systemImage: "waveform.path.ecg",
            handler: { host.openTab(.tools) }
        ))
        list.append(WorkspaceAction(
            id: "quiet.toggle",
            title: model.quietHours.manualQuietMode ? "Disable Quiet Hours Mute" : "Toggle Quiet Hours Mute",
            subtitle: "Suppress non-critical notch alerts",
            keywords: ["quiet", "mute", "dnd", "focus", "alerts", "hours"],
            systemImage: model.quietHours.manualQuietMode ? "bell.slash.fill" : "moon.fill",
            handler: { model.quietHours.setManualQuietMode(!model.quietHours.manualQuietMode) }
        ))
        list.append(WorkspaceAction(
            id: "facetime.open",
            title: "Open FaceTime",
            subtitle: "Launch Apple FaceTime",
            keywords: ["facetime", "call", "video", "audio"],
            systemImage: "video.fill",
            handler: { model.quietHours.openFaceTime() }
        ))
        list.append(WorkspaceAction(
            id: "dragSnap.toggle",
            title: model.windowDragSnap.isEnabled ? "Disable Drag-Window-to-Notch Snap" : "Toggle Drag-Window-to-Notch Snap",
            subtitle: "Show magnetic snap zones when dragging near the notch",
            keywords: ["drag", "snap", "window", "notch", "magnetic", "zones"],
            systemImage: "rectangle.topthird.inset.filled",
            handler: { model.windowDragSnap.setEnabled(!model.windowDragSnap.isEnabled) }
        ))
        list.append(WorkspaceAction(
            id: "haptics.toggle",
            title: model.haptics.hapticsEnabled ? "Disable Trackpad Haptics" : "Toggle Trackpad Haptics",
            subtitle: "Enable or mute tactile feedback across Dynamic Pill",
            keywords: ["haptics", "feedback", "trackpad", "vibrate", "toggle"],
            systemImage: "hand.tap",
            handler: { model.haptics.setHapticsEnabled(!model.haptics.hapticsEnabled) }
        ))
        list.append(WorkspaceAction(
            id: "settings.toggleTheme",
            title: "Toggle Settings Appearance (Obsidian / Cyber Aurora)",
            subtitle: "Current: \(model.settingsTheme.appearance.title)",
            keywords: ["theme", "appearance", "obsidian", "titanium", "cyber", "aurora", "settings"],
            systemImage: "paintpalette",
            handler: {
                let next: SettingsAppearance = model.settingsTheme.appearance == .obsidianTitanium ? .cyberAurora : .obsidianTitanium
                model.settingsTheme.setAppearance(next)
            }
        ))
        list.append(WorkspaceAction(
            id: "nav.openBattery",
            title: "Open Battery & Power",
            subtitle: "Inspect battery status and energy mode",
            moduleID: .power,
            keywords: ["power", "charging", "energy"],
            systemImage: "battery.100",
            isEnabled: model.battery.hasBattery,
            disabledReason: "No battery detected",
            handler: { host.openBattery() }
        ))
        list.append(WorkspaceAction(
            id: "nav.openSettings",
            title: "Open Settings",
            subtitle: "Configure presentation mode, modules, and shortcuts",
            keywords: ["preferences", "config", "customize"],
            systemImage: "gearshape",
            handler: { host.openSettings() }
        ))

        // Presentation & Layout
        let targetMode: PresentationMode = model.workspace.presentationMode == .notch ? .menuBar : .notch
        list.append(WorkspaceAction(
            id: "mode.toggle",
            title: "Switch to \(targetMode.title)",
            subtitle: "Current: \(model.workspace.presentationMode.title)",
            keywords: ["display", "presentation", "notch", "capsule", "menu bar", "mode"],
            systemImage: targetMode == .notch ? "rectangle.topthird.inset.filled" : "menubar.rectangle",
            handler: { model.workspace.setPresentationMode(targetMode) }
        ))

        let targetLayout: CompactLayoutMode = model.workspace.compactLayout == .multipleIndicators ? .singleMain : .multipleIndicators
        list.append(WorkspaceAction(
            id: "layout.toggle",
            title: "Compact Layout: \(targetLayout.title)",
            subtitle: "Current: \(model.workspace.compactLayout.title)",
            keywords: ["compact", "indicators", "single", "multiple", "layout"],
            systemImage: "square.grid.2x2",
            handler: { model.workspace.setCompactLayout(targetLayout) }
        ))

        let targetOrder: ActivityOrderMode = model.workspace.orderMode == .fixed ? .automaticPriority : .fixed
        list.append(WorkspaceAction(
            id: "order.toggle",
            title: "Ordering: \(targetOrder.title)",
            subtitle: "Current: \(model.workspace.orderMode.title)",
            keywords: ["order", "priority", "fixed", "sort"],
            systemImage: "arrow.up.arrow.down",
            handler: { model.workspace.setOrderMode(targetOrder) }
        ))

        list.append(WorkspaceAction(
            id: "fullscreen.toggle",
            title: model.workspace.hideInFullscreen ? "Keep Visible in Fullscreen" : "Hide in Fullscreen",
            subtitle: "Controls whether the capsule hides in fullscreen apps",
            keywords: ["fullscreen", "hide", "show", "space"],
            systemImage: model.workspace.hideInFullscreen ? "eye" : "eye.slash",
            handler: { model.workspace.setHideInFullscreen(!model.workspace.hideInFullscreen) }
        ))

        // Selected-player playback controls (affect ONLY the selected player)
        let hasMedia = model.media.state.hasMedia
        let selectedName = model.media.playerName(model.media.state.sourceBundleID)
        let noMediaReason = hasMedia ? nil : "No active media player selected"
        list.append(WorkspaceAction(
            id: "media.playPause",
            title: model.media.state.isPlaying ? "Pause \(selectedName)" : "Play \(selectedName)",
            subtitle: hasMedia ? model.media.state.title : "Selected player playback",
            moduleID: .music,
            keywords: ["music", "play", "pause", "toggle", "playback"],
            systemImage: model.media.state.isPlaying ? "pause.fill" : "play.fill",
            isEnabled: hasMedia,
            disabledReason: noMediaReason,
            handler: { model.media.togglePlayPause() }
        ))
        list.append(WorkspaceAction(
            id: "media.next",
            title: "Next Track",
            subtitle: hasMedia ? "On \(selectedName)" : nil,
            moduleID: .music,
            keywords: ["music", "skip", "forward", "next"],
            systemImage: "forward.fill",
            isEnabled: hasMedia,
            disabledReason: noMediaReason,
            handler: { model.media.nextTrack() }
        ))
        list.append(WorkspaceAction(
            id: "media.previous",
            title: "Previous Track",
            subtitle: hasMedia ? "On \(selectedName)" : nil,
            moduleID: .music,
            keywords: ["music", "back", "previous"],
            systemImage: "backward.fill",
            isEnabled: hasMedia,
            disabledReason: noMediaReason,
            handler: { model.media.previousTrack() }
        ))
        list.append(WorkspaceAction(
            id: "lyrics.toggle",
            title: model.lyrics.isPanelOpen ? "Hide Lyrics" : "Show Lyrics",
            subtitle: model.lyricsEnabled ? "Synchronized lyrics for \(selectedName)" : "Disabled in settings",
            moduleID: .lyrics,
            keywords: ["lyrics", "karaoke", "text"],
            systemImage: "quote.bubble",
            isEnabled: model.lyricsEnabled,
            disabledReason: "Lyrics are disabled in settings",
            handler: {
                host.openTab(.music)
                model.toggleLyrics()
            }
        ))

        // File Shelf actions (exact existing semantics — no invented AirDrop cancel/retry)
        let latestItem = model.tray.items.first
        let hasItems = latestItem != nil
        list.append(WorkspaceAction(
            id: "shelf.paste",
            title: "Paste to File Shelf",
            subtitle: "Add clipboard files, images, or text to the shelf",
            moduleID: .fileTray,
            keywords: ["tray", "clipboard", "paste", "add"],
            systemImage: "doc.on.clipboard",
            handler: {
                model.tray.pasteFromClipboard()
                host.openTab(.fileTray)
            }
        ))
        list.append(WorkspaceAction(
            id: "shelf.openLatest",
            title: "Open Latest Shelf Item",
            subtitle: latestItem?.fileName,
            moduleID: .fileTray,
            keywords: ["tray", "open", "file"],
            systemImage: "arrow.up.forward.app",
            isEnabled: hasItems,
            disabledReason: "File shelf is empty",
            handler: {
                guard let item = model.tray.items.first else { return }
                model.tray.open(item)
            }
        ))
        list.append(WorkspaceAction(
            id: "shelf.shareLatest",
            title: "Share Latest Item via AirDrop",
            subtitle: latestItem?.fileName,
            moduleID: .fileTray,
            keywords: ["tray", "airdrop", "share", "send"],
            systemImage: "paperplane",
            isEnabled: hasItems,
            disabledReason: "File shelf is empty",
            handler: {
                guard let item = model.tray.items.first else { return }
                model.airDrop.present([item.url])
            }
        ))
        list.append(WorkspaceAction(
            id: "shelf.removeLatest",
            title: "Remove Latest Shelf Item",
            subtitle: latestItem?.fileName,
            moduleID: .fileTray,
            keywords: ["tray", "delete", "remove"],
            systemImage: "trash",
            isEnabled: hasItems,
            disabledReason: "File shelf is empty",
            handler: {
                guard let item = model.tray.items.first else { return }
                model.tray.remove(item)
            }
        ))

        // Clock controls (reusing ClockControls)
        let currentTimer = model.clock.current
        list.append(WorkspaceAction(
            id: "clock.start5",
            title: "Start 5-Minute Timer",
            subtitle: "Uses the Clock Minutes Shortcut",
            moduleID: .clock,
            keywords: ["timer", "clock", "5m"],
            systemImage: "timer",
            handler: { model.clockControls.perform(.start(5), clock: model.clock) }
        ))
        list.append(WorkspaceAction(
            id: "clock.start25",
            title: "Start 25-Minute Focus Timer",
            subtitle: "Uses the Clock Minutes Shortcut",
            moduleID: .clock,
            keywords: ["timer", "clock", "pomodoro", "focus", "25m"],
            systemImage: "timer",
            handler: { model.clockControls.perform(.start(25), clock: model.clock) }
        ))
        if let currentTimer, !currentTimer.stopwatch {
            let pauseOrResume: ClockCommand = currentTimer.paused ? .resume : .pause
            list.append(WorkspaceAction(
                id: "clock.pauseResume",
                title: currentTimer.paused ? "Resume Timer" : "Pause Timer",
                subtitle: currentTimer.text,
                moduleID: .clock,
                keywords: ["timer", "clock", "pause", "resume"],
                systemImage: currentTimer.paused ? "play.fill" : "pause.fill",
                handler: { model.clockControls.perform(pauseOrResume, clock: model.clock) }
            ))
            list.append(WorkspaceAction(
                id: "clock.reset",
                title: "Reset Timer",
                subtitle: currentTimer.text,
                moduleID: .clock,
                keywords: ["timer", "clock", "reset", "cancel", "stop"],
                systemImage: "arrow.counterclockwise",
                handler: { model.clockControls.perform(.reset, clock: model.clock) }
            ))
        }

        // System / App
        list.append(WorkspaceAction(
            id: "power.toggleAlwaysShow",
            title: model.alwaysShowBattery ? "Hide Idle Battery %" : "Always Show Battery %",
            subtitle: "Keep battery indicator visible when idle",
            moduleID: .power,
            keywords: ["battery", "idle", "always"],
            systemImage: "battery.100",
            handler: { model.setIdleBattery(!model.alwaysShowBattery) }
        ))
        list.append(WorkspaceAction(
            id: "power.keepAwake",
            title: model.keepAwake.isActive ? "Disable Keep Awake" : "Enable Keep Awake",
            subtitle: "Prevent display sleep while active",
            moduleID: .power,
            keywords: ["caffeinate", "awake", "sleep", "display"],
            systemImage: model.keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
            handler: { model.keepAwake.toggle() }
        ))
        list.append(WorkspaceAction(
            id: "display.hideNotch",
            title: model.workspace.hideNotchEnabled ? "Show Hardware Notch Cutout" : "Hide Notch with Black Bar",
            subtitle: "Blends notched display menu bar to solid black",
            keywords: ["notch", "hide", "black", "menu bar", "bezel"],
            systemImage: model.workspace.hideNotchEnabled ? "rectangle.topthird.inset.filled" : "rectangle.fill",
            handler: { model.workspace.setHideNotchEnabled(!model.workspace.hideNotchEnabled) }
        ))
        list.append(WorkspaceAction(
            id: "panel.resetSize",
            title: "Reset Panel Size",
            subtitle: "Restore default \(Int(WorkspacePreferences.defaultPanelWidth))×\(Int(WorkspacePreferences.defaultPanelHeight)) dimensions",
            keywords: ["resize", "width", "height", "default", "panel"],
            systemImage: "arrow.counterclockwise.circle",
            handler: { model.workspace.resetPanelSize() }
        ))
        let styles = AltHUDStyle.allCases
        let currentStyleIndex = styles.firstIndex(of: model.workspace.altHUDStyle) ?? 0
        let nextStyle = styles[(currentStyleIndex + 1) % styles.count]
        list.append(WorkspaceAction(
            id: "hud.cycleStyle",
            title: "HUD Style: \(nextStyle.title)",
            subtitle: "Current: \(model.workspace.altHUDStyle.title)",
            moduleID: .systemHUD,
            keywords: ["hud", "volume", "brightness", "style", "edge", "gauge", "capsule"],
            systemImage: "dial.medium",
            handler: { model.workspace.setAltHUDStyle(nextStyle) }
        ))
        list.append(WorkspaceAction(
            id: "music.toggleUnderNotchWave",
            title: model.workspace.underNotchWaveformEnabled ? "Hide Under-Notch Music Wave" : "Show Under-Notch Music Wave",
            subtitle: "Toggle reactive light-bars along the bottom edge of the notch",
            moduleID: .music,
            keywords: ["wave", "waveform", "music", "light", "notch", "visualizer"],
            systemImage: "waveform",
            handler: { model.workspace.setUnderNotchWaveformEnabled(!model.workspace.underNotchWaveformEnabled) }
        ))

        // Audio output switching
        for device in model.audioOutputs.devices {
            list.append(WorkspaceAction(
                id: "audio.select.\(device.uid)",
                title: "Audio Output: \(device.name)",
                subtitle: device.isDefault ? "Active output device" : "Switch default output",
                moduleID: .systemHUD,
                keywords: ["audio", "output", "speaker", "headphones", "airpods", "sound"],
                systemImage: device.symbol,
                isEnabled: !device.isDefault,
                disabledReason: "Already the active output device",
                handler: { _ = model.audioOutputs.select(device) }
            ))
        }

        // Detached menu-bar tab toggles
        for id in model.workspace.orderedEnabledTabModules() {
            let detached = model.workspace.isDetached(id)
            list.append(WorkspaceAction(
                id: "tab.detach.\(id.rawValue)",
                title: detached ? "Re-attach \(id.title) Tab" : "Detach \(id.title) to Menu Bar",
                subtitle: detached ? "Return \(id.title) to main workspace panel" : "Pin \(id.title) as its own menu-bar item",
                moduleID: id,
                keywords: ["detach", "reattach", "menu bar", "tab", "pin"],
                systemImage: detached ? "rectangle.compress.vertical" : "rectangle.expand.vertical",
                handler: { model.workspace.toggleDetached(id) }
            ))
        }

        // Milestone 3 utilities, meeting kit, alerts, clipboard, snippets & pinned apps
        list.append(WorkspaceAction(
            id: "tool.eyedropper",
            title: "Pick Color (Eyedropper)",
            subtitle: "Sample any pixel and copy #HEX to clipboard",
            keywords: ["color", "eyedropper", "hex", "picker", "sample"],
            systemImage: "eyedropper",
            handler: { model.pickColor() }
        ))
        list.append(WorkspaceAction(
            id: "meeting.toggleMicMute",
            title: model.meetingKit.isMicMuted ? "Unmute Microphones" : "Mute All Microphones",
            subtitle: model.meetingKit.micUser.map { "In use by \($0)" } ?? "Toggle default input device mute",
            keywords: ["mic", "microphone", "mute", "unmute", "meeting", "call"],
            systemImage: model.meetingKit.isMicMuted ? "mic.fill" : "mic.slash.fill",
            handler: { _ = model.meetingKit.toggleMicMute() }
        ))
        if let volume = model.volumes.latestAlert {
            list.append(WorkspaceAction(
                id: "volume.ejectLatest",
                title: "Eject \(volume.name)",
                subtitle: volume.isDiskImage ? "Unmount disk image" : "Safely eject removable volume",
                keywords: ["usb", "eject", "drive", "disk", "unmount", "dmg"],
                systemImage: "eject.fill",
                handler: { model.volumes.eject(volume) }
            ))
        }
        if let downloadURL = model.receipts.latestDownload {
            list.append(WorkspaceAction(
                id: "downloads.revealLatest",
                title: "Reveal \(downloadURL.lastPathComponent) in Finder",
                subtitle: "Open recently downloaded file",
                keywords: ["download", "reveal", "finder", "file"],
                systemImage: "arrow.down.circle.fill",
                handler: { model.receipts.revealLatestDownload() }
            ))
        }
        if !model.clipboard.entries.isEmpty {
            list.append(WorkspaceAction(
                id: "clipboard.clear",
                title: "Clear Clipboard History",
                subtitle: "Remove all \(model.clipboard.entries.count) in-memory entries",
                keywords: ["clipboard", "clear", "history", "wipe"],
                systemImage: "trash",
                handler: { model.clipboard.clearAll() }
            ))
            for entry in model.clipboard.entries.prefix(5) {
                var keywords = ["clipboard", "paste", "copy", "history"]
                if let ocr = entry.ocrText, !ocr.isEmpty {
                    keywords.append(ocr)
                }
                if let name = entry.fileURL?.lastPathComponent {
                    keywords.append(name)
                }
                list.append(WorkspaceAction(
                    id: "clipboard.\(entry.id.uuidString)",
                    title: "Copy: \(entry.displayTitle.prefix(48))",
                    subtitle: entry.ocrText != nil ? "Clipboard Image (OCR)" : "Clipboard \(entry.kind.rawValue.capitalized)",
                    keywords: keywords,
                    systemImage: entry.kind == .image ? "photo" : (entry.kind == .file ? "doc" : "doc.on.clipboard"),
                    handler: { model.clipboard.copyToClipboard(entry) }
                ))
            }
        }
        for snippet in model.snippets.snippets {
            list.append(WorkspaceAction(
                id: "snippet.\(snippet.id.uuidString)",
                title: "Snippet: \(snippet.title)",
                subtitle: snippet.trigger.isEmpty ? "Copy snippet to clipboard" : "Trigger: \(snippet.trigger)",
                keywords: ["snippet", "text", "template", snippet.trigger, snippet.body],
                systemImage: "text.insert",
                handler: { _ = model.snippets.pasteSnippet(snippet) }
            ))
        }
        for app in model.snippets.pinnedApps {
            list.append(WorkspaceAction(
                id: "app.\(app.id.uuidString)",
                title: "Open \(app.name)",
                subtitle: "Pinned app launcher",
                keywords: ["app", "open", "launch", app.bundleID],
                systemImage: "app.dashed",
                handler: { model.snippets.openApp(app) }
            ))
        }

        list.append(WorkspaceAction(
            id: "app.checkUpdates",
            title: "Check for Updates",
            subtitle: "Query GitHub Releases for a newer version",
            keywords: ["update", "version", "release"],
            systemImage: "arrow.down.circle",
            handler: { model.updater.checkForUpdates(userInitiated: true) }
        ))

        return list
    }

    static func filter(actions: [WorkspaceAction], query: String) -> [WorkspaceAction] {
        actions.filter { $0.matches(query: query) }
    }
}
