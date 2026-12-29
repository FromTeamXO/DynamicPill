import AppKit
import Combine
import SwiftUI

private struct InstrumentalDotsView: View {
    let active: Bool
    let playing: Bool
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active || !playing || reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: active ? 9 : 6) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = t * 3.1 - Double(index) * 0.55
                    let wave = (active && playing && !reduceMotion) ? (sin(phase) * 0.5 + 0.5) : 0.45
                    Circle()
                        .fill(Color.white.opacity(active ? (0.52 + wave * 0.48) : 0.28))
                        .frame(width: active ? 9.5 : 6.5, height: active ? 9.5 : 6.5)
                        .scaleEffect(active ? (0.80 + wave * 0.30) : 1.0)
                        .offset(y: (active && playing && !reduceMotion) ? (-wave * 3.5) : 0)
                }
            }
            .padding(.vertical, 5)
        }
    }
}

private struct InlineLyricsPressStyle: ButtonStyle {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.93 : (hovering ? 1.06 : 1)))
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: hovering)
            .animation(reduceMotion ? nil : .smooth(duration: 0.10), value: configuration.isPressed)
            .onHover { hovering = $0 }
    }
}

private struct InlineLyricRowView: View {
    let line: LyricLine
    let index: Int
    let activeIndex: Int?
    let isPlaying: Bool
    let canSeek: Bool
    let reduceMotion: Bool
    let onTap: () -> Void

    @State private var hovering = false

    private var isActive: Bool { activeIndex == index }

    private var isPast: Bool {
        guard let activeIndex else { return false }
        return index < activeIndex
    }

    private var distance: Int {
        guard let activeIndex else { return index + 1 }
        return abs(index - activeIndex)
    }

    // Keep font size & weight uniform across lines so text never jitters or reflows.
    private var baseOpacity: Double {
        guard activeIndex != nil else {
            return index == 0 ? 0.92 : max(0.14, 0.46 - Double(index) * 0.06)
        }
        if isActive { return 1.0 }
        if isPast { return distance == 1 ? 0.28 : 0.16 }
        switch distance {
        case 1: return 0.46
        case 2: return 0.39
        case 3: return 0.32
        case 4: return 0.25
        case 5: return 0.19
        case 6: return 0.13
        default: return 0.09
        }
    }

    private var textOpacity: Double {
        if isActive { return 1.0 }
        if hovering && canSeek { return max(0.78, baseOpacity) }
        return baseOpacity
    }

    var body: some View {
        Button {
            if canSeek {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                onTap()
            }
        } label: {
            Group {
                if line.isInstrumental {
                    InstrumentalDotsView(active: isActive, playing: isPlaying, reduceMotion: reduceMotion)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(line.text)
                        .font(.system(size: 19.5, weight: .bold))
                        .lineSpacing(1.5)
                        .foregroundStyle(.white.opacity(textOpacity))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovering && canSeek ? Color.white.opacity(0.07) : Color.clear)
            )
            .overlay(alignment: .trailing) {
                if hovering && canSeek {
                    Text(formatTimestamp(line.time))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.60))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.38), in: Capsule())
                        .padding(.trailing, 4)
                        .transition(.opacity)
                }
            }
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .help(canSeek ? "Jump to \(formatTimestamp(line.time))" : "")
        .animation(reduceMotion ? nil : .smooth(duration: 0.34), value: isActive)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: baseOpacity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
    }

    private func formatTimestamp(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct WindowScreenObserver: NSViewRepresentable {
    let onScreenChange: (CGFloat?) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onScreenChange = onScreenChange
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onScreenChange = onScreenChange
        nsView.scheduleScreenReport()
    }

    static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
        nsView.stopObserving()
    }

    final class ObserverView: NSView {
        var onScreenChange: ((CGFloat?) -> Void)?
        private weak var observedWindow: NSWindow?
        nonisolated(unsafe) private var screenObserver: NSObjectProtocol?
        private var lastReportedHeight: CGFloat?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            rebindWindowObserver()
            scheduleScreenReport()
        }

        private func rebindWindowObserver() {
            guard observedWindow !== window else { return }
            stopObserving()
            observedWindow = window
            guard let window else { return }
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeScreenNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.reportScreenIfChanged()
                }
            }
        }

        func scheduleScreenReport() {
            DispatchQueue.main.async { [weak self] in
                self?.reportScreenIfChanged()
            }
        }

        private func reportScreenIfChanged() {
            let height = window?.screen?.visibleFrame.height
            guard height != lastReportedHeight else { return }
            lastReportedHeight = height
            onScreenChange?(height)
        }

        func stopObserving() {
            if let screenObserver {
                NotificationCenter.default.removeObserver(screenObserver)
                self.screenObserver = nil
            }
            observedWindow = nil
        }

        deinit {
            if let screenObserver {
                NotificationCenter.default.removeObserver(screenObserver)
            }
        }
    }
}

struct InlineLyricsSection: View {
    @ObservedObject var media: MediaRemoteController
    @ObservedObject var lyrics: LyricsController
    let onTogglePin: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var isVisible = false
    @State private var isLyricsListVisible = false
    @State private var screenVisibleHeight: CGFloat?
    @State private var displayElapsed: TimeInterval = 0
    @State private var manualScrollUntil: Date = .distantPast
    @State private var pendingScrollTask: Task<Void, Never>?
    @State private var syncTimer = Timer.publish(every: 0.12, on: .main, in: .common)
    @State private var syncTimerConnection: (any Cancellable)?

    private var state: NowPlayingState { media.state }

    private var drawerHeight: CGFloat {
        let visible = screenVisibleHeight ?? NSScreen.main?.visibleFrame.height ?? 900
        return min(max(round(visible - 320), 340), 470)
    }

    private var shouldRunSyncTimer: Bool {
        isVisible && lyrics.isPanelOpen && state.isPlaying
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isHovering || lyrics.isPinned {
                HStack(spacing: 5) {
                    Button {
                        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                        onTogglePin()
                    } label: {
                        Image(systemName: lyrics.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(lyrics.isPinned ? .black : .white.opacity(0.88))
                            .frame(width: 22, height: 22)
                            .background(
                                lyrics.isPinned ? Color.white.opacity(0.92) : Color.white.opacity(0.12),
                                in: Circle()
                            )
                    }
                    .buttonStyle(InlineLyricsPressStyle())
                    .opacity(isHovering ? 1 : 0.55)
                    .help(lyrics.isPinned ? "Unpin tray" : "Keep tray open while working")
                    .accessibilityLabel(lyrics.isPinned ? "Unpin lyrics tray" : "Pin lyrics tray")

                    if isHovering {
                        Button {
                            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
                            onClose()
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.88))
                                .frame(width: 22, height: 22)
                                .background(Color.white.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(InlineLyricsPressStyle())
                        .help("Collapse lyrics")
                        .accessibilityLabel("Collapse lyrics")
                    }
                }
                .padding(.top, 6)
                .padding(.trailing, 2)
                .transition(.opacity)
            }
        }
        .frame(height: drawerHeight)
        .background(
            WindowScreenObserver { height in
                screenVisibleHeight = height
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        )
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                isHovering = hovering
            }
        }
        .onAppear {
            isVisible = true
            displayElapsed = lyrics.interpolatedElapsed()
            lyrics.updateActiveLine(at: displayElapsed)
            updateSyncTimer()
        }
        .onDisappear {
            isVisible = false
            isLyricsListVisible = false
            stopSyncTimer()
            pendingScrollTask?.cancel()
            pendingScrollTask = nil
        }
        .onReceive(syncTimer) { _ in
            guard shouldRunSyncTimer else {
                stopSyncTimer()
                return
            }
            let nowElapsed = lyrics.interpolatedElapsed()
            displayElapsed = nowElapsed
            lyrics.updateActiveLine(at: nowElapsed)
        }
        .onChange(of: lyrics.isPanelOpen) { _, _ in
            updateSyncTimer()
        }
        .onChange(of: state.isPlaying) { _, isPlaying in
            updateSyncTimer()
            if isVisible && isPlaying {
                displayElapsed = lyrics.interpolatedElapsed()
                lyrics.updateActiveLine(at: displayElapsed)
            }
        }
        .onChange(of: state.elapsedTime) { _, newValue in
            displayElapsed = newValue
            lyrics.updateActiveLine(at: newValue)
        }
        .onChange(of: media.trackChangeToken) { _, _ in
            manualScrollUntil = .distantPast
            displayElapsed = state.elapsedTime
        }
    }

    private func updateSyncTimer() {
        if shouldRunSyncTimer {
            if syncTimerConnection == nil {
                syncTimerConnection = syncTimer.connect()
            }
        } else {
            stopSyncTimer()
        }
    }

    private func stopSyncTimer() {
        syncTimerConnection?.cancel()
        syncTimerConnection = nil
    }

    @ViewBuilder
    private var content: some View {
        if !state.hasMedia {
            placeholder(
                symbol: "music.note.list",
                title: "Play something to see lyrics",
                subtitle: "Supports Apple Music, Spotify, and browser media."
            )
        } else {
            switch lyrics.phase {
            case .idle, .loading:
                VStack(spacing: 11) {
                    ProgressView().controlSize(.small).tint(.white.opacity(0.8))
                    Text("Finding lyrics…")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.60))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .loaded(let track):
                if track.isSynced {
                    syncedLyricsView(lines: track.syncedLines)
                } else if track.instrumental {
                    VStack(spacing: 12) {
                        InstrumentalDotsView(active: true, playing: state.isPlaying, reduceMotion: reduceMotion)
                        Text("Instrumental")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let plain = track.plainLyrics {
                    plainLyricsView(plain)
                } else {
                    notFoundView
                }

            case .notFound:
                notFoundView

            case .error(let message):
                placeholder(
                    symbol: "wifi.exclamationmark",
                    title: message,
                    subtitle: "Check your connection and try again.",
                    actionTitle: "Retry",
                    action: { lyrics.retry() }
                )
            }
        }
    }

    private func syncedLyricsView(lines: [LyricLine]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 17) {
                    Spacer(minLength: 10)
                    ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                        InlineLyricRowView(
                            line: line,
                            index: index,
                            activeIndex: lyrics.activeIndex,
                            isPlaying: state.isPlaying,
                            canSeek: media.canControl,
                            reduceMotion: reduceMotion
                        ) {
                            manualScrollUntil = .distantPast
                            displayElapsed = line.time
                            lyrics.seek(to: line)
                            scrollToLine(line.id, proxy: proxy, animated: !reduceMotion)
                        }
                        .id(line.id)
                    }
                    Spacer(minLength: 180)
                }
                .padding(.top, 4)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black.opacity(0.85), location: 0.06),
                        .init(color: .black, location: 0.13),
                        .init(color: .black, location: 0.78),
                        .init(color: .black.opacity(0.35), location: 0.92),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 8).onChanged { _ in
                    manualScrollUntil = Date().addingTimeInterval(3.5)
                }
            )
            .onAppear {
                isLyricsListVisible = true
                if let active = lyrics.activeIndex, lines.indices.contains(active) {
                    let id = lines[active].id
                    pendingScrollTask?.cancel()
                    pendingScrollTask = Task { @MainActor in
                        await Task.yield()
                        guard !Task.isCancelled, isLyricsListVisible else { return }
                        scrollToLine(id, proxy: proxy, animated: false)
                    }
                }
            }
            .onDisappear {
                isLyricsListVisible = false
                pendingScrollTask?.cancel()
                pendingScrollTask = nil
            }
            .onChange(of: lyrics.activeIndex) { _, newIndex in
                guard isLyricsListVisible, Date() >= manualScrollUntil,
                      let newIndex, lines.indices.contains(newIndex) else { return }
                let id = lines[newIndex].id
                pendingScrollTask?.cancel()
                pendingScrollTask = Task { @MainActor in
                    guard !Task.isCancelled, isLyricsListVisible else { return }
                    scrollToLine(id, proxy: proxy, animated: !reduceMotion)
                }
            }
        }
    }

    private func scrollToLine(_ id: String, proxy: ScrollViewProxy, animated: Bool) {
        let anchor = UnitPoint(x: 0.5, y: 0.14)
        if animated {
            withAnimation(.spring(response: 0.50, dampingFraction: 0.88)) {
                proxy.scrollTo(id, anchor: anchor)
            }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }

    private func plainLyricsView(_ text: String) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Unsynced lyrics")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.11), in: Capsule())

                Text(text)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.86))
                    .lineSpacing(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 42)
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.05),
                    .init(color: .black, location: 0.88),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var notFoundView: some View {
        placeholder(
            symbol: "text.quote",
            title: "No lyrics found",
            subtitle: "LRCLIB didn't have lyrics for this track.",
            actionTitle: "Try Again",
            action: { lyrics.retry() }
        )
    }

    private func placeholder(
        symbol: String,
        title: String,
        subtitle: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.white.opacity(0.36))
            Text(title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.84))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(InlineLyricsPressStyle())
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.14), in: Capsule())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
