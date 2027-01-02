import AppKit
import SwiftUI

struct MusicPreview: View {
    @ObservedObject var media: MediaRemoteController
    let levels: MusicLevels
    var body: some View {
        PlayerSection(mediaController: media, levels: levels, preview: true)
            .frame(width: 288)
            .background { if media.otherPlayers.isEmpty { FrostedSurface(tint: media.state.artwork == nil ? nil : media.state.accentColor) } }
            .environment(\.colorScheme, .dark)
    }
}

struct PlayerSection: View {
    let levels: MusicLevels
    let preview: Bool
    let lyrics: LyricsController?
    let lyricsEnabled: Bool
    let onToggleLyrics: (() -> Void)?
    init(
        mediaController: MediaRemoteController,
        levels: MusicLevels,
        preview: Bool = false,
        lyrics: LyricsController? = nil,
        lyricsEnabled: Bool = false,
        onToggleLyrics: (() -> Void)? = nil
    ) {
        self.mediaController = mediaController
        self.levels = levels
        self.preview = preview
        self.lyrics = lyrics
        self.lyricsEnabled = lyricsEnabled
        self.onToggleLyrics = onToggleLyrics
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
                        .background {
                            ZStack {
                                RoundedRectangle(cornerRadius: 19, style: .continuous)
                                    .fill(PremiumPalette.obsidianTop.opacity(0.94))
                                ObsidianCardSurface(cornerRadius: 19)
                            }
                        }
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
                    HStack(spacing: 10) {
                        if let platform = mediaController.currentPlatformTheme {
                            let calmPrimary = PremiumPalette.calmAccent(from: platform.primaryColor)
                            let calmSecondary = PremiumPalette.calmAccent(from: platform.secondaryColor)
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [calmPrimary.opacity(0.85), calmSecondary.opacity(0.72)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Image(systemName: platform.symbol)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(PremiumPalette.inkPrimary)
                            }
                            .frame(width: 46, height: 46)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(PremiumPalette.pearl.opacity(0.24), lineWidth: 0.55)
                            )
                        } else {
                            PlayerCover(animator: mediaController.cover)
                                .scaleEffect(46.0 / 55.0)
                                .frame(width: 46, height: 46)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                                        .strokeBorder(PremiumPalette.pearl.opacity(0.18), lineWidth: 0.55)
                                        .allowsHitTesting(false)
                                )
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                RollingTrackTitle(
                                    text: state.hasMedia ? state.title : mediaController.musicAccessDenied ? "Allow Music access" : "Not Playing",
                                    hovered: isHoveringHeader,
                                    reduceMotion: reduceMotion
                                )
                                if let platform = mediaController.currentPlatformTheme {
                                    let calmPrimary = PremiumPalette.calmAccent(from: platform.primaryColor)
                                    let calmSecondary = PremiumPalette.calmAccent(from: platform.secondaryColor)
                                    HStack(spacing: 3) {
                                        Image(systemName: platform.symbol)
                                            .font(.system(size: 8.5, weight: .bold))
                                        Text(platform.displayName)
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    .foregroundStyle(PremiumPalette.inkPrimary)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(
                                        LinearGradient(
                                            colors: [calmPrimary.opacity(0.45), calmSecondary.opacity(0.32)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        ),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(calmPrimary.opacity(0.45), lineWidth: 0.55)
                                    )
                                    .fixedSize()
                                }
                            }
                            if !(mediaController.musicAccessDenied && !state.hasMedia) {
                                Text(mediaSubtitle)
                                    .font(.system(size: 11.5)).foregroundStyle(PremiumPalette.inkSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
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
            if !state.hasMedia {
                // Idle shortcuts below also work without Automation access.
                EmptyView()
            } else if !mediaController.canTransport {
                Button { mediaController.openMusicApp() } label: {
                    Label("Open " + state.sourceAppName, systemImage: "arrow.up.forward.app")
                        .font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.07), in: Capsule())
                }.buttonStyle(.plain)
            } else {
                if state.duration > 0 {
                    HStack(spacing: 9) {
                        Text(formatTime(displayedElapsed)).fixedSize()
                        scrubberBar
                        Text("−" + formatTime(displayedRemaining)).fixedSize()
                    }
                    .foregroundStyle(PremiumPalette.inkSecondary)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                }
                if let platform = mediaController.currentPlatformTheme {
                    let calmPrimary = PremiumPalette.calmAccent(from: platform.primaryColor)
                    HStack(spacing: 4) {
                        Text("Speed")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(PremiumPalette.inkTertiary)
                            .fixedSize()
                        Spacer(minLength: 4)
                        ForEach(MediaPlatformTheme.supportedSpeeds, id: \.self) { rate in
                            let selected = abs(mediaController.playbackSpeed - rate) < 0.01
                            let label: String = {
                                if rate == 0.5 { return "0.5×" }
                                if rate == 1.0 { return "1×" }
                                if rate == 1.25 { return "1.25×" }
                                if rate == 1.5 { return "1.5×" }
                                if rate == 2.0 { return "2×" }
                                return String(format: "%.2g×", rate)
                            }()
                            Button {
                                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                                mediaController.setPlaybackSpeed(rate)
                            } label: {
                                Text(label)
                                    .font(.system(size: 10.5, weight: selected ? .bold : .medium, design: .rounded))
                                    .lineLimit(1)
                                    .fixedSize()
                                    .foregroundStyle(selected ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(selected ? calmPrimary.opacity(0.32) : PremiumPalette.cardRecessed)
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(selected ? calmPrimary.opacity(0.55) : PremiumPalette.cardStroke, lineWidth: 0.55)
                                            )
                                    )
                            }
                            .buttonStyle(PressStyle())
                            .focusEffectDisabled()
                        }
                    }
                    .padding(.top, 1)
                }
                ZStack {
                    // Keep the 5 transport buttons dead-centered inside the card.
                    HStack(spacing: preview ? 36 : (lyricsEnabled && mediaController.currentPlatformTheme == nil ? 10 : 16)) {
                        controlButton(systemName: "backward.fill", size: preview ? 21 : 13.5) {
                            mediaController.previousTrack()
                        }.help("Previous track")
                        if !preview {
                            controlButton(systemName: "gobackward.10", size: 13.5) { mediaController.skipBackward(10) }
                        }
                        controlButton(systemName: state.isPlaying ? "pause.fill" : "play.fill", size: 16.5, isPrimary: true) {
                            mediaController.togglePlayPause()
                        }.accessibilityLabel(state.isPlaying ? "Pause" : "Play")
                        if !preview {
                            controlButton(systemName: "goforward.10", size: 13.5) { mediaController.skipForward(10) }
                        }
                        controlButton(systemName: "forward.fill", size: preview ? 21 : 13.5) {
                            mediaController.nextTrack()
                        }.help("Next track")
                    }
                    if !preview && mediaController.currentPlatformTheme == nil {
                        HStack {
                            FavoriteTrackButton(
                                isFavorited: mediaController.isCurrentTrackFavorited,
                                sourceName: state.sourceAppName
                            ) {
                                mediaController.toggleFavorite()
                            }
                            Spacer()
                            if lyricsEnabled {
                                lyricsButton
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .disabled(mediaController.sendingToggle)
            }
            if let message = mediaController.toggleHint {
                Text(message).font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if !state.hasMedia && !preview {
                HStack(spacing: 8) {
                    shortcut("Music", id: PlaybackDeck.music)
                    shortcut("Spotify", id: PlaybackDeck.spotify)
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: state.title)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: state.isPlaying)
        .padding(preview ? 16 : 12)
        .background {
            let radius: CGFloat = preview ? 26 : 22
            let cardTint = mediaController.currentPlatformTheme?.primaryColor ?? (state.artwork != nil ? state.accentColor : nil)
            ZStack {
                if !mediaController.otherPlayers.isEmpty {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(PremiumPalette.obsidianTop.opacity(0.95))
                }
                ObsidianCardSurface(
                    tint: cardTint,
                    elevated: !mediaController.otherPlayers.isEmpty,
                    cornerRadius: radius
                )
            }
        }
        .onChange(of: state.sourceBundleID) { _, _ in
            dragProgress = nil
            mediaController.cancelScrubbing()
        }
        .contentShape(RoundedRectangle(cornerRadius: preview ? 26 : 22, style: .continuous))
    }

    private func shortcut(_ name: String, id: String) -> some View {
        Button { mediaController.openPlayer(id) } label: {
            HStack(spacing: 6) {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable().frame(width: 22, height: 22)
                } else {
                    Image(systemName: "music.note")
                }
                Text(name).font(.system(size: 12, weight: .semibold))
                Image(systemName: "arrow.up.right").font(.system(size: 9)).foregroundStyle(PremiumPalette.inkTertiary)
            }
            .foregroundStyle(PremiumPalette.inkPrimary.opacity(0.90))
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(PremiumPalette.cardRecessed, in: Capsule())
            .overlay(Capsule().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Open " + name)
    }

    private var scrubberBar: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !state.isPlaying || reduceMotion)) { timeline in
            let wavePhase = timeline.date.timeIntervalSinceReferenceDate * 5.2
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let midY = geo.size.height * 0.5
                let progress = CGFloat(min(max(displayedProgress, 0), 1))
                let splitX = width * progress
                let amplitude: CGFloat = (state.isPlaying && !reduceMotion) ? (isHoveringScrubber || dragProgress != nil ? 3.2 : 2.6) : 0
                let thumbRadius: CGFloat = isHoveringScrubber || dragProgress != nil ? 5.0 : 4.0

                Canvas { context, _ in
                    // Remaining straight track line.
                    if splitX < width {
                        var remaining = Path()
                        remaining.move(to: CGPoint(x: splitX, y: midY))
                        remaining.addLine(to: CGPoint(x: width, y: midY))
                        context.stroke(
                            remaining,
                            with: .color(.white.opacity(0.16)),
                            style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                        )
                    }

                    // Moto-style continuous sinusoidal wave along elapsed segment.
                    if splitX > 0.5 {
                        var wave = Path()
                        let step: CGFloat = 1.5
                        let wavelength: Double = 16.0
                        var x: CGFloat = 0
                        while x <= splitX {
                            let y = midY + amplitude * CGFloat(sin((Double(x) / wavelength) * 2.0 * .pi - wavePhase))
                            if x == 0 {
                                wave.move(to: CGPoint(x: x, y: y))
                            } else {
                                wave.addLine(to: CGPoint(x: x, y: y))
                            }
                            x += step
                        }
                        if x - step < splitX {
                            let y = midY + amplitude * CGFloat(sin((Double(splitX) / wavelength) * 2.0 * .pi - wavePhase))
                            wave.addLine(to: CGPoint(x: splitX, y: y))
                        }
                        let strokeColor = state.accentColor == .clear ? PremiumPalette.pearl : PremiumPalette.calmAccent(from: state.accentColor)
                        context.stroke(
                            wave,
                            with: .color(strokeColor.opacity(0.92)),
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Crisp pearl thumb dot at splitX.
                    let thumbY = midY + amplitude * CGFloat(sin((Double(splitX) / 16.0) * 2.0 * .pi - wavePhase))
                    let dotRect = CGRect(
                        x: splitX - thumbRadius,
                        y: thumbY - thumbRadius,
                        width: thumbRadius * 2,
                        height: thumbRadius * 2
                    )
                    context.fill(Path(ellipseIn: dotRect), with: .color(PremiumPalette.pearl))
                }
                .contentShape(Rectangle())
                .onHover { hovering in
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.18)) {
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
        }
        .frame(height: 16)
    }

    @ViewBuilder
    private var lyricsButton: some View {
        if let lyrics {
            LyricsToggleButton(lyrics: lyrics, accentColor: state.accentColor, onToggle: onToggleLyrics)
        }
    }

    private func controlButton(systemName: String, size: CGFloat, isPrimary: Bool = false, action: @escaping () -> Void) -> some View {
        let side: CGFloat = isPrimary ? 34 : (preview ? 36 : 30)
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size, weight: isPrimary ? .semibold : .medium))
                .foregroundStyle(isPrimary ? PremiumPalette.obsidianBottom : PremiumPalette.inkPrimary.opacity(0.88))
                .frame(width: side, height: side)
                .background {
                    if isPrimary {
                        Circle().fill(PremiumPalette.pearl)
                    } else {
                        Circle()
                            .fill(PremiumPalette.cardRecessed)
                            .overlay(Circle().strokeBorder(PremiumPalette.cardStroke, lineWidth: 0.55))
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
    }

    private var mediaSubtitle: String {
        guard state.hasMedia else { return "Start music or browser media" }
        return PlaybackDisplayFormatter.subtitle(
            artist: state.artist,
            album: state.album,
            sourceAppName: state.sourceAppName,
            sourceBundleID: state.sourceBundleID,
            hasMultiplePlayers: !mediaController.otherPlayers.isEmpty
        )
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        PlaybackDisplayFormatter.formatTime(seconds)
    }
}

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
