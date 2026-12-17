import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct FrostedSurface: View {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        if reduce {
            shape.fill(Color(white: 0.10))
                .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.9))
        } else {
            shape.fill(.ultraThinMaterial)
                .overlay(
                    shape.fill(LinearGradient(colors: [Color(red: 0.04, green: 0.12, blue: 0.17).opacity(0.42),
                                                      .black.opacity(0.32)], startPoint: .top, endPoint: .bottom))
                )
                .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.9))
        }
    }
}

struct ActivityPanel: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var sensors: SensorActivityMonitor
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var receipts: AirDropReceipts
    @State private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let levels: MusicLevels
    let pinTray: () -> Void
    init(model: ActivityModel, levels: MusicLevels, pinTray: @escaping () -> Void) {
        self.pinTray = pinTray
        self.levels = levels
        self.model = model
        sensors = model.sensors
        battery = model.battery
        receipts = model.receipts
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Live Activities").font(.system(size: 15, weight: .semibold))
                Spacer()
                if battery.hasBattery {
                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                            model.showBattery.toggle()
                            if model.showBattery {
                                model.showSettings = false
                                battery.refreshEnergyDetails()
                            }
                        }
                    } label: {
                        BatteryReadout(percent: battery.percentage, powered: battery.onExternalPower)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(model.showBattery ? .white.opacity(0.14) : .clear, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .focusEffectDisabled()
                    .help("Battery & Energy Mode")
                    .accessibilityLabel("Battery controls")
                }
                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                        model.showSettings.toggle()
                        if model.showSettings { model.showBattery = false }
                    }
                } label: {
                    Image(systemName: model.showSettings ? "xmark" : "ellipsis")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.1), in: Circle())
                }
                .buttonStyle(PressStyle())
                .focusEffectDisabled()
                .help("Activity settings")
                .accessibilityLabel("Activity settings")
            }
            .padding(.bottom, 12)

            if model.showBattery && battery.hasBattery {
                BatteryControlSection(battery: battery)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }

            if model.showSettings {
                ActivitySettings(model: model, receipts: receipts)
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }

            PlayerSection(mediaController: model.media, levels: levels)
            separator
            ClockSection(clock: model.clock, controls: model.clockControls)
            separator
            FileSection(trayManager: model.tray, airDrop: model.airDrop, receipts: receipts, targeted: targeted, pinTray: pinTray)
            if sensors.hasActiveSensor {
                separator
                HStack(spacing: 14) {
                    if let user = sensors.microphoneUser {
                        HStack(spacing: 5) {
                            Image(systemName: "mic.fill").foregroundStyle(.orange)
                            Text(user == "In use" ? "Microphone in use" : user)
                                .lineLimit(1).truncationMode(.tail)
                        }
                        .help("Microphone · \(user)")
                    }
                    Spacer(minLength: 0)
                    if sensors.isCameraActive {
                        Label("Camera in use", systemImage: "video.fill")
                            .labelStyle(SensorLabelStyle()).fixedSize()
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.84))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: 358)
        .background { FrostedSurface() }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(.cyan.opacity(0.8), lineWidth: 2).allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: sensors.hasActiveSensor)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: targeted)
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            pinTray()
            for provider in providers {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL else { return }
                    Task { @MainActor in model.tray.addFiles(urls: [url]) }
                }
            }
            return !providers.isEmpty
        }
        .environment(\.colorScheme, .dark)
        .focusEffectDisabled()
        .transaction { if reduceMotion { $0.disablesAnimations = true; $0.animation = nil } }
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.11)).frame(height: 0.7).padding(.vertical, 14)
    }
}

private struct ActivitySettings: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var receipts: AirDropReceipts
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Always show battery % when idle", isOn: Binding(
                get: { model.alwaysShowBattery }, set: model.setIdleBattery))
            Button("Welcome & Permissions…") {
                model.showSettings = false
                WelcomeWindow.shared.show(model)
            }
            Toggle("Icons only", isOn: Binding(get: { model.compact.iconsOnly },
                set: { model.setIconsOnly($0) }))
            Toggle("Show incoming AirDrops", isOn: Binding(get: { receipts.enabled },
                set: { receipts.setEnabled($0) }))
            if receipts.unavailable {
                Button("Allow Downloads access…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(.link)
            } else {
                Text("Checks transfer metadata on new files in Downloads.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Divider()
            GestureSettings()
            Divider()
            HStack {
                Text("Dynamic Pill " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Dev")).foregroundStyle(.secondary)
                Spacer()
                Button("Refresh Music") { model.media.retryMusic() }
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct GestureSettings: View {
    @AppStorage(GesturePreferences.tracksKey) private var tracks = true
    @AppStorage(GesturePreferences.volumeKey) private var volume = true
    @AppStorage(GesturePreferences.reverseTracksKey) private var reverseTracks = false
    @AppStorage(GesturePreferences.reverseVolumeKey) private var reverseVolume = false

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            GridRow {
                Text("Two-finger swipes").frame(maxWidth: .infinity, alignment: .leading)
                Text("Enable")
                Text("Invert")
            }.font(.caption.weight(.medium)).foregroundStyle(.secondary)
            row("Tracks", symbol: "arrow.left.arrow.right", enabled: $tracks, inverted: $reverseTracks,
                hint: reverseTracks ? "Left skips forward" : "Right skips forward")
            row("Volume", symbol: "arrow.up.arrow.down", enabled: $volume, inverted: $reverseVolume,
                hint: reverseVolume ? "Down raises volume" : "Up raises volume")
        }
    }

    private func row(_ name: String, symbol: String, enabled: Binding<Bool>,
                     inverted: Binding<Bool>, hint: String) -> some View {
        GridRow {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(.mint).frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 12, weight: .medium))
                    Text(enabled.wrappedValue ? hint : "Off").font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle("Enable " + name + " swipes", isOn: enabled).labelsHidden().gridColumnAlignment(.center)
            Toggle("Invert " + name + " swipes", isOn: inverted).labelsHidden().gridColumnAlignment(.center)
                .disabled(!enabled.wrappedValue)
        }
    }
}

private struct BatteryControlSection: View {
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
            .foregroundStyle(.white.opacity(0.68))

            Divider().overlay(.white.opacity(0.1))

            VStack(alignment: .leading, spacing: 6) {
                Text("Energy Mode")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))

                ForEach(visibleModes, id: \.self) { mode in
                    let active = battery.energyMode == mode
                    Button {
                        battery.setEnergyMode(mode)
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(active ? Color.accentColor : Color.white.opacity(0.14), in: Circle())
                            Text(mode.title)
                                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(.white.opacity(active ? 0.98 : 0.82))
                            Spacer()
                            if active {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.accentColor)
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
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().overlay(.white.opacity(0.1))

            if battery.significantEnergyApps.isEmpty {
                Text("No Apps Using Significant Energy")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.58))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Using Significant Energy")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                    ForEach(battery.significantEnergyApps) { app in
                        HStack {
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text("\(Int(app.cpuPercent.rounded()))% CPU")
                                .monospacedDigit()
                                .foregroundStyle(.white.opacity(0.62))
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
                        .foregroundStyle(.white.opacity(0.55))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.top, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
        }
        .padding(12)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct SensorLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon.foregroundStyle(.green); configuration.title }
    }
}

struct MusicPreview: View {
    @ObservedObject var media: MediaRemoteController
    let levels: MusicLevels
    var body: some View {
        PlayerSection(mediaController: media, levels: levels, preview: true)
            .frame(width: 288)
            .background { if media.otherPlayers.isEmpty { FrostedSurface() } }
            .environment(\.colorScheme, .dark)
    }
}

private struct PlayerSection: View {
    @ObservedObject var levels: MusicLevels
    let preview: Bool
    init(mediaController: MediaRemoteController, levels: MusicLevels, preview: Bool = false) {
        self.mediaController = mediaController
        self.levels = levels
        self.preview = preview
    }
    @ObservedObject var mediaController: MediaRemoteController
    @State private var dragProgress: Double?
    @State private var isHoveringScrubber = false
    @State private var isHoveringHeader = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var displayedProgress: Double { dragProgress ?? mediaController.state.progress }
    private var displayedElapsed: Double {
        if let dragProgress { return dragProgress * mediaController.state.duration }
        return mediaController.state.elapsedTime
    }
    private var displayedRemaining: Double { max(0, mediaController.state.duration - displayedElapsed) }
    private var state: NowPlayingState { mediaController.state }

    var body: some View {
        VStack(spacing: -12) {
            frontCard
                .id(state.sourceBundleID)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(y: 20).combined(with: .opacity),
                    removal: .scale(scale: 0.96).combined(with: .opacity)))
                .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
                .zIndex(3)
            if !mediaController.otherPlayers.isEmpty {
                VStack(spacing: -12) {
                    ForEach(mediaController.otherPlayers.prefix(2), id: \.sourceBundleID) { player in
                        Button { mediaController.selectPlayer(player.sourceBundleID) } label: {
                            HStack(spacing: 8) {
                                CoverTile(face: CoverFace(art: player.artwork ?? player.sourceAppIcon),
                                          side: 23, radius: 6, tint: .white)
                                Text(player.title).font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 2)
                                if player.sourceAppName != player.title {
                                    Text(player.sourceAppName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }

                            }.padding(.horizontal, 12).frame(height: 37).contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .padding(.top, 14).padding(.bottom, 3)
                        .background(Color(red: 0.24, green: 0.31, blue: 0.37), in: RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                        .padding(.horizontal, player.sourceBundleID == mediaController.otherPlayers.first?.sourceBundleID ? 0 : 8)
                        .zIndex(player.sourceBundleID == mediaController.otherPlayers.first?.sourceBundleID ? 2 : 1)
                        .help("Bring " + player.sourceAppName + " to the front")
                    }
                    if mediaController.otherPlayers.count > 2 {
                        Menu("More players (\(mediaController.otherPlayers.count - 2))") {
                            ForEach(mediaController.otherPlayers.dropFirst(2), id: \.sourceBundleID) { player in
                                Button(player.sourceAppName + " · " + player.title) {
                                    mediaController.selectPlayer(player.sourceBundleID)
                                }
                            }
                        }.padding(.horizontal, 12).padding(.top, 17).padding(.bottom, 6)
                    }
                }

                .padding(.horizontal, 8)
                .disabled(mediaController.isScrubbing)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(TrackSwipeRegion(media: mediaController))
        .animation(reduceMotion ? nil : .smooth(duration: 0.32),
                   value: mediaController.otherPlayers.map(\.sourceBundleID))
    }

    private var frontCard: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button { mediaController.openMusicApp() } label: {
                    HStack(spacing: 12) {
                        PlayerCover(animator: mediaController.cover)
                        VStack(alignment: .leading, spacing: 3) {
                            RollingTrackTitle(
                                text: state.hasMedia ? state.title : mediaController.musicAccessDenied ? "Allow Music access" : "Not Playing",
                                hovered: isHoveringHeader,
                                reduceMotion: reduceMotion
                            )
                            if !(mediaController.musicAccessDenied && !state.hasMedia) {
                                Text(mediaSubtitle)
                                    .font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        if state.isPlaying {
                            WaveformView(bars: levels.bars)
                        }
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        isHoveringHeader = hovering
                    }
                }
                .buttonStyle(PressStyle())
                .focusEffectDisabled()
                .help(state.hasMedia && !state.sourceAppName.isEmpty ? "Open \(state.sourceAppName)" : "Open Music")
                .accessibilityLabel(state.hasMedia && !state.sourceAppName.isEmpty ? "Open \(state.sourceAppName)" : "Open Music")

                if mediaController.musicAccessDenied && !state.hasMedia {
                    Button("Open Automation settings") { mediaController.openAutomationSettings() }
                        .buttonStyle(.link)
                } else if !state.hasMedia && !state.isPlaying {
                    Button { mediaController.retryMusic() } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }.buttonStyle(.plain).help("Refresh Music")
                }
            }
            if !mediaController.canControl && mediaController.hasDirectToggle {
                controlButton(systemName: state.isPlaying ? "pause.fill" : "play.fill", size: 26) {
                    mediaController.togglePlayPause()
                }.accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                .disabled(mediaController.sendingToggle)
                if let message = mediaController.toggleHint {
                    Text(message).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            } else if !mediaController.canControl {
                Label("Open " + state.sourceAppName, systemImage: "arrow.up.forward.app")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.07), in: Capsule())
            } else {
                if state.duration > 0 {
                    HStack(spacing: 9) {
                        Text(formatTime(displayedElapsed)).fixedSize()
                        scrubberBar
                        Text("−" + formatTime(displayedRemaining)).fixedSize()
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                }
                HStack(spacing: preview ? 40 : 19) {
                    controlButton(systemName: "backward.fill", size: preview ? 23 : 17) {
                        mediaController.previousTrack()
                    }.help("Previous track")
                    if !preview {
                        controlButton(systemName: "gobackward.10", size: 18) { mediaController.skipBackward(10) }
                    }
                    controlButton(systemName: state.isPlaying ? "pause.fill" : "play.fill", size: 26) {
                        mediaController.togglePlayPause()
                    }.accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                    if !preview {
                        controlButton(systemName: "goforward.10", size: 18) { mediaController.skipForward(10) }
                    }
                    controlButton(systemName: "forward.fill", size: preview ? 23 : 17) {
                        mediaController.nextTrack()
                    }.help("Next track")
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: state.title)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: state.isPlaying)
        .padding(preview ? 16 : 12)
        .background {
            RoundedRectangle(cornerRadius: preview ? 26 : 22, style: .continuous)
                .fill(mediaController.otherPlayers.isEmpty
                      ? Color.white.opacity(preview ? 0.025 : 0.055)
                      : Color(red: 0.15, green: 0.19, blue: 0.23))
        }
        .onChange(of: state.sourceBundleID) { _, _ in
            dragProgress = nil
            mediaController.cancelScrubbing()
        }
        .contentShape(RoundedRectangle(cornerRadius: preview ? 26 : 22, style: .continuous))
        .onTapGesture {
            mediaController.openMusicApp()
        }
    }
    private var scrubberBar: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = max(0, min(width, width * CGFloat(displayedProgress)))
            let barHeight: CGFloat = isHoveringScrubber || dragProgress != nil ? 11 : 9

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(.white.opacity(0.18))
                    .frame(height: barHeight)

                Capsule(style: .continuous)
                    .fill(.white.opacity(0.57))
                    .frame(width: fillWidth, height: barHeight)
                    .animation(!reduceMotion && dragProgress == nil ? .linear(duration: 0.11) : nil, value: fillWidth)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) {
                    isHoveringScrubber = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let pct = min(max(Double(value.location.x / width), 0), 1)
                        if dragProgress == nil {
                            mediaController.beginScrubbing()
                        }
                        dragProgress = pct
                        mediaController.updateScrubbing(progress: pct)
                    }
                    .onEnded { value in
                        let pct = min(max(Double(value.location.x / width), 0), 1)
                        dragProgress = nil
                        mediaController.endScrubbing(progress: pct)
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
                    }
            )
        }
        .frame(height: 16)
    }

    private func controlButton(systemName: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private var mediaSubtitle: String {
        guard state.hasMedia else { return "Start music or browser media" }
        if state.artist == "Audio output" { return state.artist }
        let detail = state.artist.isEmpty ? state.album : state.artist
        if !detail.isEmpty && !state.sourceAppName.isEmpty && (state.sourceBundleID != "com.apple.Music" || !mediaController.otherPlayers.isEmpty) {
            return "\(detail) · \(state.sourceAppName)"
        }
        return detail.isEmpty ? (state.sourceAppName.isEmpty ? "Playing" : state.sourceAppName) : detail
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}

// Compositing the dial as one fixed-size view keeps the symbol and both
// rings concentric when the preset row disappears and the panel resizes.
private struct RollingTrackTitle: View {
    let text: String
    let hovered: Bool
    let reduceMotion: Bool
    @State private var rollStart: Date = Date()
    @State private var introOffset: CGFloat = 0

    private var naturalWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: 15, weight: .semibold)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
    }

    var body: some View {
        GeometryReader { geo in
            let available = max(1, geo.size.width)
            let overflow = max(0, naturalWidth - available)
            let activeRoll = !reduceMotion && overflow > 1

            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !activeRoll)) { context in
                let offsetX = activeRoll ? scrollOffset(at: context.date, overflow: overflow) : 0
                let rollingLeftEdge = offsetX < -0.5 ? 0.06 : 0.0
                Text(text)
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.opacity)
                    .offset(x: offsetX + introOffset)
                    .frame(width: available, alignment: .leading)
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(rollingLeftEdge > 0 ? 0 : 1), location: 0),
                                .init(color: .white, location: rollingLeftEdge),
                                .init(color: .white, location: overflow > 1 ? 0.88 : 1),
                                .init(color: .white.opacity(overflow > 1 ? 0.08 : 1), location: 1)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            }
        }
        .frame(height: 20)
        .onAppear { rollStart = Date() }
        .onChange(of: text) { _, _ in
            triggerIntroRoll()
        }
        .onChange(of: hovered) { _, isHovered in
            guard isHovered, !reduceMotion else { return }
            rollStart = Date()
            if naturalWidth <= 190 {
                introOffset = 5
                withAnimation(.spring(duration: 0.34, bounce: 0.12)) {
                    introOffset = 0
                }
            }
        }
    }

    private func triggerIntroRoll() {
        rollStart = Date()
        guard !reduceMotion else { introOffset = 0; return }
        introOffset = 7
        withAnimation(.spring(duration: 0.36, bounce: 0.08)) {
            introOffset = 0
        }
    }

    private func scrollOffset(at date: Date, overflow: CGFloat) -> CGFloat {
        let elapsed = max(0, date.timeIntervalSince(rollStart))
        let hold = hovered ? 0.45 : 0.95
        let travel = max(1.0, Double(overflow) / 30.0)
        let cycle = hold * 2 + travel * 2
        let t = elapsed.truncatingRemainder(dividingBy: cycle)
        let ease: (Double) -> CGFloat = { u in
            let c = min(1, max(0, u))
            return CGFloat(c * c * (3 - 2 * c))
        }
        if t < hold { return 0 }
        if t < hold + travel { return -overflow * ease((t - hold) / travel) }
        if t < hold * 2 + travel { return -overflow }
        return -overflow * (1 - ease((t - hold * 2 - travel) / travel))
    }
}

struct TimerDial: View {
    let fraction: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(.orange.opacity(0.18), lineWidth: 3)
            Circle().trim(from: 0, to: fraction)
                .stroke(.orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .linear(duration: 0.9), value: fraction)
            Image(systemName: "timer")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
        }
        .frame(width: 40, height: 40)
        .padding(2) // Keep the entire 3-point stroke inside the compositing layer.
        .drawingGroup()
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

private struct ClockSection: View {
    @ObservedObject var clock: ClockActivity
    @ObservedObject var controls: ClockControls
    private var timer: ClockReading? { clock.current?.stopwatch == true ? nil : clock.current }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                TimerDial(fraction: timer?.fraction ?? 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(timer?.text ?? String(format: "%02d:00", controls.minutes))
                        .font(.system(size: 30, weight: .regular, design: .default))
                        .monospacedDigit().foregroundStyle(Color(red: 1, green: 0.61, blue: 0.055))
                        .contentTransition(.identity)
                    Text(statusText(for: timer))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    if timer != nil {
                        Button { controls.perform(.reset, clock: clock) } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .frame(width: 34, height: 34)
                                .background(.white.opacity(0.12), in: Circle())
                        }
                        .help("Reset timer")
                        .accessibilityLabel("Reset timer")
                    }

                    // Keep the same control through start, pause and resume.
                    // Replacing the pressed button used to overlap two symbols.
                    Button {
                        if let timer {
                            controls.perform(timer.paused ? .resume : .pause, clock: clock)
                        } else {
                            controls.perform(.start(controls.minutes), clock: clock)
                        }
                    } label: {
                        Image(systemName: timer?.paused == false ? "pause.fill" : "play.fill")
                            .contentTransition(.identity)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.black)
                            .frame(width: 38, height: 38)
                            .background(.orange, in: Circle())
                    }
                    .help(primaryLabel)
                    .accessibilityLabel(primaryLabel)
                }
                .disabled(controls.busy)
            }
            .frame(height: 54)
            .font(.system(size: 15, weight: .semibold))
            .transaction { $0.animation = nil }
            if timer == nil {
                HStack(spacing: 6) {
                    ForEach([5,10,15,25], id: \.self) { m in
                        Button("\(m)m") { controls.minutes = m }
                            .foregroundStyle(controls.minutes == m ? Color.orange : .white)
                            .frame(width: 40, height: 24)
                            .background(controls.minutes == m ? .orange.opacity(0.2) : .white.opacity(0.09), in: Capsule())
                    }
                    Spacer()
                    ForEach([-1,1], id: \.self) { delta in
                        Button(delta < 0 ? "−1m" : "+1m") { controls.minutes = min(99, max(1, controls.minutes + delta)) }
                            .frame(width: 44, height: 24).background(.white.opacity(0.09), in: Capsule())
                    }
                }.font(.system(size: 12, weight: .semibold)).disabled(controls.busy)
            }
            if let watch = clock.current, watch.stopwatch {
                HStack { Label("Stopwatch", systemImage: "stopwatch"); Spacer(); Text(watch.text).monospacedDigit() }
            }
            if let message = controls.message {
                Text(message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    if controls.needsShortcut, let url = Bundle.main.url(forResource: ClockCommand.name, withExtension: "shortcut") {
                        Button("Add Shortcut…") { NSWorkspace.shared.open(url) }.foregroundStyle(.orange)
                    }
                    if controls.needsAccessibility {
                        Button("Open Accessibility Settings…") { controls.openAccessibilitySettings() }.foregroundStyle(.orange)
                        Button("Open Clock") { controls.openClockApp() }.foregroundStyle(.secondary)
                    }
                }
                .font(.caption.weight(.medium))
            }
        }
        .buttonStyle(PressStyle())
    }

    private var primaryLabel: String {
        guard let timer else { return "Start Clock timer" }
        return timer.paused ? "Resume timer" : "Pause timer"
    }

    private func statusText(for timer: ClockReading?) -> String {
        switch controls.activeCommand {
        case .start: return "Starting…"
        case .pause: return "Pausing…"
        case .resume: return "Resuming…"
        case .reset: return "Resetting…"
        case nil: break
        }
        return timer.map { $0.paused ? "Clock · Paused" : "Clock · Running" } ?? "Clock timer"
    }
}

private struct FileSection: View {
    @ObservedObject var trayManager: DropTrayManager
    @ObservedObject var airDrop: AirDropController
    @ObservedObject var receipts: AirDropReceipts
    let targeted: Bool
    let pinTray: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 7) {
                Text("File Tray").font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
                if !trayManager.items.isEmpty {
                    Button("Clear") { trayManager.clearAll() }.disabled(trayManager.importing)
                        .foregroundStyle(.white.opacity(0.68))
                }
                Button { pinTray(); trayManager.pasteFromClipboard() } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .padding(.horizontal, 9).frame(height: 26)
                        .background(.white.opacity(0.09), in: Capsule())
                }
                Button {
                    airDrop.present(trayManager.items.map(\.url))
                } label: {
                    HStack(spacing: 4) {
                        if let status = airDrop.status {
                            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || status != .active)) { context in
                                TransferMark(status: status, phase: (context.date.timeIntervalSinceReferenceDate / 1.25).truncatingRemainder(dividingBy: 1), compact: true)
                            }
                        } else { AirDropMark() }
                        Text(trayManager.items.count > 1 ? "AirDrop All" : "AirDrop")
                    }
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(.cyan.opacity(0.12), in: Capsule())
                }
                .disabled(airDrop.isPresenting || trayManager.importing)
            }
            .font(.system(size: 11.5, weight: .medium))
            .buttonStyle(PressStyle())

            if trayManager.items.isEmpty {
                Label(targeted ? "Release to add files" : "Drop files here or on the pill", systemImage: "tray.and.arrow.down")
                    .foregroundStyle(targeted ? Color.cyan : .white.opacity(0.58))
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(.white.opacity(0.033), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(trayManager.items) { item in trayItemCard(item) }
                    }
                }.frame(height: 90)
            }
            if trayManager.importing {
                Text("Adding files…").font(.system(size: 12)).foregroundStyle(.secondary)
            } else if let message = trayManager.notice {
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
            } else if let url = receipts.latest {
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    HStack {
                        AirDropMark()
                        Text("Received \(url.lastPathComponent)").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "folder")
                    }
                }.buttonStyle(.plain).font(.system(size: 12))
            } else if let message = airDrop.message {
                Text(message).font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: trayManager.notice)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: trayManager.items)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: targeted)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: receipts.latest)
    }

    private func trayItemCard(_ item: TrayItem) -> some View {
        VStack(spacing: 5) {
            Image(nsImage: trayManager.icon(for: item))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 32, height: 32)

            Text(item.fileName)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .frame(width: 66)

            HStack(spacing: 6) {
                Button { airDrop.present([item.url]) } label: {
                    AirDropMark()
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.cyan)
                }
                .buttonStyle(PressStyle())
                .disabled(airDrop.isPresenting)
                .help("AirDrop \(item.fileName)")
                .accessibilityLabel("AirDrop \(item.fileName)")

                SharePickerButton(url: item.url)

                Button {
                    trayManager.reveal(item)
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(PressStyle())

                Button {
                    trayManager.remove(item)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(count: 2) {
            trayManager.open(item)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
    }

}
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Response(label: configuration.label, pressed: configuration.isPressed)
    }

    private struct Response: View {
        let label: ButtonStyleConfiguration.Label
        let pressed: Bool
        @State private var hovering = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            label
                .contentShape(Rectangle())
                .scaleEffect(reduceMotion ? 1 : pressed ? 0.965 : hovering && enabled ? 1.025 : 1)
                .brightness(enabled && hovering ? 0.07 : 0)
                .opacity(pressed ? 0.8 : 1)
                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: hovering)
                .animation(reduceMotion ? nil : .smooth(duration: pressed ? 0.13 : 0.24), value: pressed)
                .onHover { hovering = $0 }
        }
    }
}

private struct SharePickerButton: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 16, height: 14))
        button.isBordered = false
        button.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share")
        button.contentTintColor = NSColor.white.withAlphaComponent(0.75)
        button.target = context.coordinator
        button.action = #selector(Coordinator.openPicker(_:))
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.url = url
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject {
        var url: URL
        init(url: URL) { self.url = url }

        @MainActor @objc func openPicker(_ sender: NSButton) {
            let picker = NSSharingServicePicker(items: [url])
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
