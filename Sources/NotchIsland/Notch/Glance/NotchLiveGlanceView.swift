import AppKit
import SwiftUI

enum LiveGlancePrimary: Equatable, Sendable {
    case media
    case timer
    case meeting
    case transfer
    case idle
}

struct LiveGlanceChipItem: Identifiable, Equatable, Sendable {
    let id: String
    let symbol: String
    let title: String
    let tintKey: String
    let targetTab: ActivityTab?
    let targetPlayerBundleID: String?
}

struct LiveGlanceSummary: Equatable, Sendable {
    let primary: LiveGlancePrimary
    let secondaryChips: [LiveGlanceChipItem]
    let targetTab: ActivityTab?

    static func build(
        hasMedia: Bool,
        isMediaPlaying: Bool,
        otherPlayers: [(bundleID: String, label: String, isPlaying: Bool, symbol: String)] = [],
        timerText: String?,
        isMicActive: Bool,
        isMicMuted: Bool,
        isCameraActive: Bool,
        airDropActive: Bool,
        stagedFileCount: Int,
        volumeAlertName: String?,
        latestDownloadName: String?
    ) -> LiveGlanceSummary {
        let hasTimer = timerText?.isEmpty == false
        let hasMeeting = isMicActive || isMicMuted || isCameraActive
        let hasTransfer = airDropActive || volumeAlertName != nil || latestDownloadName != nil

        let primary: LiveGlancePrimary
        let targetTab: ActivityTab?
        if hasMedia && isMediaPlaying {
            primary = .media
            targetTab = .music
        } else if hasTimer {
            primary = .timer
            targetTab = .clock
        } else if hasMedia {
            primary = .media
            targetTab = .music
        } else if hasMeeting {
            primary = .meeting
            targetTab = nil
        } else if hasTransfer {
            primary = .transfer
            targetTab = .fileTray
        } else {
            primary = .idle
            targetTab = nil
        }

        var chips: [LiveGlanceChipItem] = []

        if primary == .media {
            for other in otherPlayers.prefix(2) {
                chips.append(LiveGlanceChipItem(
                    id: "other.\(other.bundleID)",
                    symbol: other.symbol,
                    title: other.label,
                    tintKey: other.isPlaying ? "sage" : "muted",
                    targetTab: .music,
                    targetPlayerBundleID: other.bundleID
                ))
            }
        }

        if primary != .timer, let timerText, !timerText.isEmpty {
            chips.append(LiveGlanceChipItem(
                id: "clock.live",
                symbol: "timer",
                title: timerText,
                tintKey: "amber",
                targetTab: .clock,
                targetPlayerBundleID: nil
            ))
        }

        if primary != .meeting && hasMeeting {
            let title = isMicMuted ? "Muted" : (isCameraActive ? "Cam Live" : "Mic Live")
            let symbol = isMicMuted ? "mic.slash.fill" : (isCameraActive ? "video.fill" : "mic.fill")
            let tintKey = isMicMuted ? "rose" : (isCameraActive ? "sage" : "amber")
            chips.append(LiveGlanceChipItem(
                id: "meeting.live",
                symbol: symbol,
                title: title,
                tintKey: tintKey,
                targetTab: nil,
                targetPlayerBundleID: nil
            ))
        }

        if primary != .transfer {
            if airDropActive {
                chips.append(LiveGlanceChipItem(
                    id: "airdrop.live",
                    symbol: "tray.and.arrow.down.fill",
                    title: "AirDrop",
                    tintKey: "slateBlue",
                    targetTab: .fileTray,
                    targetPlayerBundleID: nil
                ))
            } else if let volumeAlertName {
                chips.append(LiveGlanceChipItem(
                    id: "volume.live",
                    symbol: "externaldrive.fill",
                    title: volumeAlertName,
                    tintKey: "slateBlue",
                    targetTab: .fileTray,
                    targetPlayerBundleID: nil
                ))
            } else if let latestDownloadName {
                chips.append(LiveGlanceChipItem(
                    id: "download.live",
                    symbol: "arrow.down.circle.fill",
                    title: latestDownloadName,
                    tintKey: "sage",
                    targetTab: .fileTray,
                    targetPlayerBundleID: nil
                ))
            } else if stagedFileCount > 0 {
                chips.append(LiveGlanceChipItem(
                    id: "tray.count",
                    symbol: "tray.and.arrow.down.fill",
                    title: "\(stagedFileCount) \(stagedFileCount == 1 ? "file" : "files")",
                    tintKey: "slateBlue",
                    targetTab: .fileTray,
                    targetPlayerBundleID: nil
                ))
            }
        }

        return LiveGlanceSummary(
            primary: primary,
            secondaryChips: Array(chips.prefix(3)),
            targetTab: targetTab
        )
    }
}

enum NotchLiveGlanceLayout {
    static let idleWidth: CGFloat = 248
    static let activeMaxWidth: CGFloat = 368

    static func preferredWidth(for primary: LiveGlancePrimary, panelWidth: CGFloat) -> CGFloat {
        if primary == .idle { return idleWidth }
        return min(activeMaxWidth, max(320, panelWidth + 24))
    }

    /// Deterministic single-pass height estimate so `NotchOverlayHost` animates
    /// straight to the final card frame without a mid-flight resize jump.
    static func preferredHeight(
        primary: LiveGlancePrimary,
        hasMediaDuration: Bool,
        secondaryChipCount: Int
    ) -> CGFloat {
        let base: CGFloat
        switch primary {
        case .media: base = hasMediaDuration ? 106 : 78
        case .timer: base = 66
        case .meeting: base = 66
        case .transfer: base = 66
        case .idle: return 42
        }
        return base + (secondaryChipCount > 0 ? 30 : 0)
    }
}

enum PlaybackDisplayFormatter {
    static func formatTime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }

    static func subtitle(
        artist: String,
        album: String,
        sourceAppName: String,
        sourceBundleID: String,
        hasMultiplePlayers: Bool,
        platformName: String? = nil
    ) -> String {
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSource = sourceAppName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedArtist == "Audio output" {
            return platformName.map { trimmedSource.isEmpty ? $0 : "\($0) · \(trimmedSource)" } ?? trimmedArtist
        }
        if let platformName, !platformName.isEmpty {
            return trimmedSource.isEmpty ? platformName : "\(platformName) · \(trimmedSource)"
        }
        let detail = trimmedArtist.isEmpty ? trimmedAlbum : trimmedArtist
        if !detail.isEmpty && !trimmedSource.isEmpty && (sourceBundleID != "com.apple.Music" || hasMultiplePlayers) {
            return "\(detail) · \(trimmedSource)"
        }
        return detail.isEmpty ? (trimmedSource.isEmpty ? "Playing" : trimmedSource) : detail
    }

    static func notificationSubtitle(for event: PlaybackTransitionEvent) -> String {
        let base = subtitle(
            artist: event.artist,
            album: "",
            sourceAppName: event.sourceAppName,
            sourceBundleID: event.sourceBundleID,
            hasMultiplePlayers: event.sourceBundleID != "com.apple.Music",
            platformName: event.platformDisplayName
        )
        if event.duration.isFinite, event.duration > 0 {
            let elapsed = formatTime(min(max(event.elapsedTime, 0), event.duration))
            let total = formatTime(event.duration)
            return "\(base) · \(elapsed) / \(total)"
        }
        return base
    }
}

@MainActor
enum PlatformTileCache {
    private static var cache: [String: NSImage] = [:]

    static func tile(for theme: MediaPlatformTheme, side: CGFloat = 40) -> NSImage {
        let key = "\(theme.id)|\(Int(side))"
        if let existing = cache[key] { return existing }

        let size = NSSize(width: side, height: side)
        let image = NSImage(size: size, flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect, xRadius: side * 0.26, yRadius: side * 0.26)
            path.addClip()

            let primary = NSColor(PremiumPalette.calmAccent(from: theme.primaryColor))
            let secondary = NSColor(PremiumPalette.calmAccent(from: theme.secondaryColor))
            if let gradient = NSGradient(starting: primary, ending: secondary) {
                gradient.draw(in: rect, angle: -45)
            } else {
                primary.setFill()
                rect.fill()
            }

            if let symbol = NSImage(systemSymbolName: theme.symbol, accessibilityDescription: theme.displayName) {
                let config = NSImage.SymbolConfiguration(pointSize: side * 0.44, weight: .bold)
                let tinted = symbol.withSymbolConfiguration(config) ?? symbol
                let symbolSize = tinted.size
                let targetRect = NSRect(
                    x: (rect.width - symbolSize.width) / 2,
                    y: (rect.height - symbolSize.height) / 2,
                    width: symbolSize.width,
                    height: symbolSize.height
                )
                NSColor.white.set()
                tinted.draw(in: targetRect, from: .zero, operation: .sourceOver, fraction: 0.96)
            }
            return true
        }
        image.isTemplate = false
        cache[key] = image
        return image
    }
}

private struct LiveGlanceHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Refined Obsidian Titanium hover-only Live Glance surface shown while `NotchPhase == .peeking`.
/// Shows only live running activity with ambient artwork glow, interactive wavy scrubber,
/// tactile capsule controls, and a subtle bottom grabber inviting tap-to-expand.
struct NotchLiveGlanceView: View {
    @ObservedObject var model: ActivityModel
    @ObservedObject var media: MediaRemoteController
    @ObservedObject var clock: ClockActivity
    @ObservedObject var meetingKit: MeetingSurvivalController
    @ObservedObject var tray: DropTrayManager
    @ObservedObject var airDrop: AirDropController
    @ObservedObject var receipts: AirDropReceipts
    @ObservedObject var volumes: VolumeMountMonitor
    let maxWidth: CGFloat
    let onExpand: (ActivityTab?) -> Void
    let onIdealHeightChange: (CGFloat) -> Void

    @State private var isCardHovered = false
    @State private var isHoveringScrubber = false
    @State private var dragProgress: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        model: ActivityModel,
        maxWidth: CGFloat,
        onExpand: @escaping (ActivityTab?) -> Void,
        onIdealHeightChange: @escaping (CGFloat) -> Void
    ) {
        self.model = model
        self.media = model.media
        self.clock = model.clock
        self.meetingKit = model.meetingKit
        self.tray = model.tray
        self.airDrop = model.airDrop
        self.receipts = model.receipts
        self.volumes = model.volumes
        self.maxWidth = maxWidth
        self.onExpand = onExpand
        self.onIdealHeightChange = onIdealHeightChange
    }

    private var summary: LiveGlanceSummary {
        let otherItems: [(bundleID: String, label: String, isPlaying: Bool, symbol: String)] = media.otherPlayers.prefix(2).map { other in
            let appName = media.playerName(other.sourceBundleID)
            let theme = MediaPlatformTheme.detect(
                bundleID: other.sourceBundleID,
                appName: appName,
                title: other.title,
                artist: other.artist,
                album: other.album,
                host: media.activeHosts[other.sourceBundleID]
            )
            return (
                bundleID: other.sourceBundleID,
                label: theme?.displayName ?? appName,
                isPlaying: other.isPlaying,
                symbol: theme?.symbol ?? (other.isPlaying ? "play.circle.fill" : "pause.circle")
            )
        }
        return LiveGlanceSummary.build(
            hasMedia: media.state.hasMedia,
            isMediaPlaying: media.state.isPlaying,
            otherPlayers: otherItems,
            timerText: clock.current?.text,
            isMicActive: meetingKit.isMicActive,
            isMicMuted: meetingKit.isMicMuted,
            isCameraActive: meetingKit.isCameraActive,
            airDropActive: airDrop.status != nil,
            stagedFileCount: tray.items.count,
            volumeAlertName: volumes.latestAlert?.name,
            latestDownloadName: receipts.latestDownload?.lastPathComponent
        )
    }

    private var surfaceTint: Color? {
        switch summary.primary {
        case .media:
            if let platform = media.currentPlatformTheme {
                return PremiumPalette.calmAccent(from: platform.primaryColor)
            }
            return media.state.artwork != nil ? PremiumPalette.calmAccent(from: media.state.accentColor) : PremiumPalette.pearl
        case .timer:
            return PremiumPalette.amber
        case .meeting:
            return meetingKit.isMicMuted ? PremiumPalette.rose : (meetingKit.isCameraActive ? PremiumPalette.sage : PremiumPalette.amber)
        case .transfer:
            return PremiumPalette.slateBlue
        case .idle:
            return nil
        }
    }

    private var cornerRadius: CGFloat {
        summary.primary == .idle ? 20 : 24
    }

    private var targetWidth: CGFloat {
        NotchLiveGlanceLayout.preferredWidth(for: summary.primary, panelWidth: maxWidth)
    }

    var body: some View {
        let currentSummary = summary
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 6) {
            switch currentSummary.primary {
            case .media:
                mediaContent
            case .timer:
                timerContent
            case .meeting:
                meetingContent
            case .transfer:
                transferContent
            case .idle:
                idleContent
            }

            if !currentSummary.secondaryChips.isEmpty {
                secondaryChipsRow(currentSummary.secondaryChips)
            }

            if currentSummary.primary != .idle {
                HStack {
                    Spacer()
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(isCardHovered ? 0.34 : 0.16))
                        .frame(width: isCardHovered ? 34 : 26, height: 2.5)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isCardHovered)
                    Spacer()
                }
                .padding(.top, 1)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, currentSummary.primary == .idle ? 14 : 14)
        .padding(.top, currentSummary.primary == .idle ? 10 : 12)
        .padding(.bottom, currentSummary.primary == .idle ? 10 : 6)
        .frame(width: targetWidth, alignment: .leading)
        .background {
            ZStack(alignment: .topLeading) {
                ObsidianTitaniumSurface(
                    tint: surfaceTint,
                    tintStrength: currentSummary.primary == .idle ? 0.08 : 0.21,
                    cornerRadius: cornerRadius,
                    lineWidth: 0.72,
                    isHovered: isCardHovered
                )
                if let tint = surfaceTint, currentSummary.primary == .media {
                    RadialGradient(
                        colors: [tint.opacity(0.24), tint.opacity(0.06), .clear],
                        center: UnitPoint(x: 0.14, y: 0.42),
                        startRadius: 8,
                        endRadius: 150
                    )
                    .allowsHitTesting(false)
                }
            }
        }
        .clipShape(shape)
        .contentShape(shape)
        .onHover { hovering in
            isCardHovered = hovering
        }
        .onTapGesture {
            model.haptics.perform(.alignment)
            onExpand(currentSummary.targetTab)
        }
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: LiveGlanceHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(LiveGlanceHeightKey.self) { height in
            guard height > 0 else { return }
            onIdealHeightChange(height)
        }
        .accessibilityElement(children: .contain)
        .accessibilityHint("Tap to expand full Dynamic Pill workspace")
    }

    // MARK: - Media Glance Card

    private var mediaContent: some View {
        let state = media.state
        let platform = media.currentPlatformTheme
        let accent = platform.map { PremiumPalette.calmAccent(from: $0.primaryColor) }
            ?? PremiumPalette.calmAccent(from: state.accentColor, fallback: PremiumPalette.pearl)
        let subtitle = PlaybackDisplayFormatter.subtitle(
            artist: state.artist,
            album: state.album,
            sourceAppName: state.sourceAppName,
            sourceBundleID: state.sourceBundleID,
            hasMultiplePlayers: !media.otherPlayers.isEmpty,
            platformName: platform?.displayName
        )
        let shownProgress = dragProgress ?? state.progress
        let shownElapsed = dragProgress.map { $0 * state.duration } ?? state.elapsedTime
        let shownRemaining = max(0, state.duration - shownElapsed)

        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                mediaThumbnail(state: state, platform: platform, accent: accent)

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(state.title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .tracking(-0.18)
                        .foregroundStyle(PremiumPalette.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(state.isPlaying ? accent : PremiumPalette.inkTertiary)
                            .frame(width: 5, height: 5)
                        Text(subtitle)
                            .font(.system(size: 11.2, weight: .regular, design: .rounded))
                            .foregroundStyle(PremiumPalette.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if media.canTransport {
                    HStack(spacing: 3) {
                        GlanceTransportButton(symbol: "backward.fill", size: 10, help: "Previous") {
                            model.haptics.perform(.generic)
                            media.previousTrack()
                        }
                        GlanceTransportButton(
                            symbol: state.isPlaying ? "pause.fill" : "play.fill",
                            size: 11.5,
                            isPrimary: true,
                            accent: accent,
                            help: state.isPlaying ? "Pause" : "Play"
                        ) {
                            model.haptics.perform(.generic)
                            media.togglePlayPause()
                        }
                        GlanceTransportButton(symbol: "forward.fill", size: 10, help: "Next") {
                            model.haptics.perform(.generic)
                            media.nextTrack()
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(0.055))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                            )
                    )
                } else {
                    expandChevron
                }
            }

            if state.duration > 0 {
                HStack(spacing: 8) {
                    Text(PlaybackDisplayFormatter.formatTime(shownElapsed))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(isHoveringScrubber || dragProgress != nil ? PremiumPalette.inkPrimary : PremiumPalette.inkTertiary)
                        .fixedSize()

                    interactiveWaveScrubber(
                        progress: shownProgress,
                        accent: accent,
                        isPlaying: state.isPlaying
                    )

                    Text("−" + PlaybackDisplayFormatter.formatTime(shownRemaining))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(isHoveringScrubber || dragProgress != nil ? PremiumPalette.inkPrimary : PremiumPalette.inkTertiary)
                        .fixedSize()
                }
            }
        }
    }

    @ViewBuilder
    private func mediaThumbnail(state: NowPlayingState, platform: MediaPlatformTheme?, accent: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(accent.opacity(0.28))
                .frame(width: 40, height: 40)
                .offset(y: 2)
                .blur(radius: 6)
                .opacity(state.isPlaying ? 0.85 : 0.35)
                .allowsHitTesting(false)

            if let platform {
                Image(nsImage: PlatformTileCache.tile(for: platform, side: 44))
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.55)
                    )
            } else if let art = state.artwork ?? state.sourceAppIcon {
                Image(nsImage: art)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.55)
                    )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(PremiumPalette.cardRecessed)
                    Image(systemName: "music.note")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PremiumPalette.inkSecondary)
                }
                .frame(width: 44, height: 44)
            }
        }
        .frame(width: 44, height: 44)
    }

    private func interactiveWaveScrubber(progress: Double, accent: Color, isPlaying: Bool) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying || reduceMotion)) { timeline in
            let phase = timeline.date.timeIntervalSinceReferenceDate * 4.4
            GeometryReader { geo in
                let width = max(geo.size.width, 1)
                let midY = geo.size.height * 0.5
                let clamped = CGFloat(min(max(progress, 0), 1))
                let splitX = width * clamped
                let active = isHoveringScrubber || dragProgress != nil
                let amp: CGFloat = (isPlaying && !reduceMotion) ? (active ? 2.4 : 1.75) : 0
                let thumbRadius: CGFloat = active ? 4.4 : 3.4

                Canvas { context, _ in
                    // Remaining track
                    if splitX < width {
                        var rest = Path()
                        rest.move(to: CGPoint(x: splitX, y: midY))
                        rest.addLine(to: CGPoint(x: width, y: midY))
                        context.stroke(
                            rest,
                            with: .color(.white.opacity(active ? 0.24 : 0.15)),
                            style: StrokeStyle(lineWidth: active ? 2.4 : 1.9, lineCap: .round)
                        )
                    }

                    // Elapsed tapered sinusoidal wave with soft ambient under-glow
                    if splitX > 0.5 {
                        var wave = Path()
                        let step: CGFloat = 1.6
                        let wavelength: Double = 15.0
                        var x: CGFloat = 0
                        while x <= splitX {
                            let edgeFade = min(1.0, max(0.0, (splitX - x) / 10.0))
                            let y = midY + amp * edgeFade * CGFloat(sin((Double(x) / wavelength) * 2.0 * .pi - phase))
                            if x == 0 { wave.move(to: CGPoint(x: x, y: y)) }
                            else { wave.addLine(to: CGPoint(x: x, y: y)) }
                            x += step
                        }
                        if x - step < splitX {
                            wave.addLine(to: CGPoint(x: splitX, y: midY))
                        }
                        context.stroke(
                            wave,
                            with: .color(accent.opacity(0.28)),
                            style: StrokeStyle(lineWidth: 4.8, lineCap: .round, lineJoin: .round)
                        )
                        context.stroke(
                            wave,
                            with: .color(accent.opacity(0.96)),
                            style: StrokeStyle(lineWidth: active ? 2.4 : 2.0, lineCap: .round, lineJoin: .round)
                        )
                    }

                    let dot = CGRect(
                        x: splitX - thumbRadius,
                        y: midY - thumbRadius,
                        width: thumbRadius * 2,
                        height: thumbRadius * 2
                    )
                    context.fill(Path(ellipseIn: dot), with: .color(PremiumPalette.pearl))
                }
                .contentShape(Rectangle())
                .onHover { hovering in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                        isHoveringScrubber = hovering
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let pct = min(max(Double(value.location.x / width), 0), 1)
                            if dragProgress == nil { media.beginScrubbing() }
                            dragProgress = pct
                            media.updateScrubbing(progress: pct)
                        }
                        .onEnded { value in
                            let pct = min(max(Double(value.location.x / width), 0), 1)
                            dragProgress = nil
                            media.endScrubbing(progress: pct)
                            model.haptics.perform(.levelChange)
                        }
                )
            }
        }
        .frame(height: 12)
    }

    // MARK: - Other Live Glance States

    private var timerContent: some View {
        let timerText = clock.current?.text ?? "00:00"
        return HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(PremiumPalette.amber.opacity(0.16))
                    .overlay(Circle().strokeBorder(PremiumPalette.amber.opacity(0.34), lineWidth: 0.55))
                Image(systemName: "timer")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(PremiumPalette.amber)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 1.5) {
                Text("LIVE TIMER")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .tracking(0.65)
                    .foregroundStyle(Color.white.opacity(0.55))
                Text(timerText)
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PremiumPalette.inkPrimary)
            }
            Spacer(minLength: 4)
            expandChevron
        }
    }

    private var meetingContent: some View {
        let isMuted = meetingKit.isMicMuted
        let tint = isMuted ? PremiumPalette.rose : (meetingKit.isCameraActive ? PremiumPalette.sage : PremiumPalette.amber)
        let title = isMuted ? "Microphone Muted" : (meetingKit.isCameraActive ? "Camera & Meeting Live" : "Microphone Live")
        let symbol = isMuted ? "mic.slash.fill" : (meetingKit.isCameraActive ? "video.fill" : "mic.fill")

        return HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.16))
                    .overlay(Circle().strokeBorder(tint.opacity(0.34), lineWidth: 0.55))
                Image(systemName: symbol)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 1.5) {
                Text("LIVE SESSION")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .tracking(0.65)
                    .foregroundStyle(Color.white.opacity(0.55))
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                model.haptics.perform(.generic)
                _ = meetingKit.toggleMicMute()
            } label: {
                Text(isMuted ? "Unmute" : "Mute")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(isMuted ? PremiumPalette.inkPrimary : tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PremiumPalette.cardRecessed)
                            .overlay(Capsule().strokeBorder(tint.opacity(0.38), lineWidth: 0.55))
                    )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
        }
    }

    private var transferContent: some View {
        let title: String
        let symbol: String
        if airDrop.status != nil {
            title = "AirDrop Transfer"
            symbol = "tray.and.arrow.down.fill"
        } else if let vol = volumes.latestAlert {
            title = "Mounted \(vol.name)"
            symbol = "externaldrive.fill"
        } else if let download = receipts.latestDownload {
            title = download.lastPathComponent
            symbol = "arrow.down.circle.fill"
        } else {
            title = "File Shelf"
            symbol = "tray.and.arrow.down.fill"
        }

        return HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(PremiumPalette.slateBlue.opacity(0.16))
                    .overlay(Circle().strokeBorder(PremiumPalette.slateBlue.opacity(0.34), lineWidth: 0.55))
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PremiumPalette.slateBlue)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 1.5) {
                Text("LIVE ACTIVITY")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .tracking(0.65)
                    .foregroundStyle(Color.white.opacity(0.55))
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if let vol = volumes.latestAlert {
                Button("Eject") {
                    volumes.eject(vol)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.slateBlue)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(PremiumPalette.cardRecessed))
            } else if receipts.latestDownload != nil {
                Button("Reveal") {
                    receipts.revealLatestDownload()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(PremiumPalette.sage)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(PremiumPalette.cardRecessed))
            } else {
                expandChevron
            }
        }
    }

    private var idleContent: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isCardHovered ? PremiumPalette.inkPrimary : PremiumPalette.inkSecondary)
            Text("Drop files or tap to open")
                .font(.system(size: 11.8, weight: .medium, design: .rounded))
                .foregroundStyle(PremiumPalette.inkPrimary.opacity(isCardHovered ? 0.96 : 0.80))
                .lineLimit(1)
            Spacer(minLength: 4)
            expandChevron
        }
    }

    private func secondaryChipsRow(_ chips: [LiveGlanceChipItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(chips) { chip in
                    let chipColor = color(for: chip.tintKey)
                    GlanceChipButton(symbol: chip.symbol, title: chip.title, color: chipColor) {
                        model.haptics.perform(.alignment)
                        if let bundleID = chip.targetPlayerBundleID {
                            media.selectPlayerSession(bundleID)
                        }
                        onExpand(chip.targetTab)
                    }
                }
            }
        }
    }

    private var expandChevron: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(isCardHovered ? PremiumPalette.inkSecondary : PremiumPalette.inkTertiary)
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }

    private func color(for key: String) -> Color {
        switch key {
        case "sage": return PremiumPalette.sage
        case "amber": return PremiumPalette.amber
        case "rose": return PremiumPalette.rose
        case "slateBlue": return PremiumPalette.slateBlue
        default: return PremiumPalette.inkTertiary
        }
    }
}

private struct GlanceTransportButton: View {
    let symbol: String
    let size: CGFloat
    var isPrimary: Bool = false
    var accent: Color = PremiumPalette.pearl
    let help: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let side: CGFloat = isPrimary ? 29 : 25
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: isPrimary ? .bold : .semibold))
                .foregroundStyle(isPrimary ? PremiumPalette.obsidianBottom : PremiumPalette.inkPrimary.opacity(isHovered ? 1.0 : 0.86))
                .frame(width: side, height: side)
                .background {
                    if isPrimary {
                        Circle()
                            .fill(PremiumPalette.pearl)
                            .overlay(Circle().strokeBorder(accent.opacity(isHovered ? 0.45 : 0.0), lineWidth: 1.0))
                    } else {
                        Circle()
                            .fill(Color.white.opacity(isHovered ? 0.14 : 0.0))
                    }
                }
                .scaleEffect(isHovered && !reduceMotion ? 1.08 : 1.0)
                .animation(reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 0.72), value: isHovered)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct GlanceChipButton: View {
    let symbol: String
    let title: String
    let color: Color
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Circle().fill(color).frame(width: 4.5, height: 4.5)
                Image(systemName: symbol)
                    .font(.system(size: 9.2, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 10.2, weight: .medium, design: .rounded))
                    .foregroundStyle(PremiumPalette.inkPrimary.opacity(isHovered ? 0.98 : 0.84))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.8)
            .background(
                Capsule(style: .continuous)
                    .fill(isHovered ? color.opacity(0.16) : PremiumPalette.cardRecessed)
                    .overlay(Capsule().strokeBorder(color.opacity(isHovered ? 0.48 : 0.28), lineWidth: 0.55))
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
    }
}
