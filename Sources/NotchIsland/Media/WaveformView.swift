import SwiftUI

// Drive both displays smoothly with live speaker-beat analysis when permitted,
// or an expressive beat-envelope curve synced to track tempo.
@MainActor final class MusicLevels: ObservableObject {
    @Published private(set) var bars: [CGFloat] = [0,0,0,0,0]
    private var previousTick: Double?
    private var sampleDate = 0.0
    private var samplePosition = -1.0
    private var previousTitle = ""
    private var player = ""
    private var outputs: [UInt32]?
    private var nextProbe = 0.0
    private let beatMonitor: AudioBeatMonitor?
    let microphone = MicrophoneWaveform()
    private var useMicrophone = false {
        didSet {
            if !useMicrophone { microphone.stop() }
            else { beatMonitor?.stop() }
        }
    }
    private let defaults: UserDefaults
    private var allowPlaybackAnalysis: Bool {
        didSet {
            if oldValue && !allowPlaybackAnalysis { beatMonitor?.stop() }
        }
    }
    nonisolated(unsafe) private var defaultsObserver: NSObjectProtocol?

    init(liveAudio: Bool = false, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        beatMonitor = liveAudio ? AudioBeatMonitor() : nil
        allowPlaybackAnalysis = defaults.bool(forKey: "allowPlaybackAnalysis")
        useMicrophone = defaults.bool(forKey: "microphoneWaveform")
        if liveAudio {
            if useMicrophone {
                Task { @MainActor [weak self] in
                    guard let self, self.useMicrophone else { return }
                    self.microphone.requestPermission()
                }
            }
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification,
                object: defaults,
                queue: nil
            ) { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.allowPlaybackAnalysis = self.defaults.bool(forKey: "allowPlaybackAnalysis")
                        self.useMicrophone = self.defaults.bool(forKey: "microphoneWaveform")
                    }
                } else {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.allowPlaybackAnalysis = self.defaults.bool(forKey: "allowPlaybackAnalysis")
                        self.useMicrophone = self.defaults.bool(forKey: "microphoneWaveform")
                    }
                }
            }
        }
    }

    deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    func reset() {
        microphone.stop()
        nextProbe = 0
        samplePosition = -1
        previousTick = nil
        beatMonitor?.stop()
        if bars.contains(where: { $0 != 0 }) { bars = [0,0,0,0,0] }
    }

    func tick(_ state: NowPlayingState, tempo: Double,
              now: Double = ProcessInfo.processInfo.systemUptime) {
        guard state.isPlaying, state.hasMedia else { reset(); return }
        if state.elapsedTime != samplePosition || previousTitle != state.title {
            samplePosition = state.elapsedTime
            sampleDate = now
            previousTitle = state.title
        }

        // Preserve the same rise and fall times across refresh rates and
        // uneven run-loop intervals. The visual rhythm stays tied to playback.
        let dt = min(0.10, max(0, now - (previousTick ?? (now - 1.0 / 30))))
        previousTick = now
        let rise = 1 - exp(-dt / (useMicrophone || allowPlaybackAnalysis ? 0.045 : 0.13))
        let fall = 1 - exp(-dt / (useMicrophone || allowPlaybackAnalysis ? 0.095 : 0.27))
        func approach(_ targets: [CGFloat]) {
            let next = zip(bars, targets).map { current, target in
                current + (target - current) * (target > current ? rise : fall)
            }
            if next != bars { bars = next }
        }

        if let beatMonitor {
            if useMicrophone && [PlaybackDeck.music, PlaybackDeck.spotify].contains(state.sourceBundleID) {
                approach(microphone.bands(now: now) ?? [0,0,0,0,0])
                return
            } else {
                microphone.stop()
            }
            if allowPlaybackAnalysis && !useMicrophone {
                let id = state.sourceBundleID
                let isolated = [PlaybackDeck.music, PlaybackDeck.spotify].contains(id)
                if player != id || now >= nextProbe {
                    let current = isolated ? MicrophoneActivity.musicOutputs(id) : nil
                    if current != outputs || player != id {
                        beatMonitor.stop()
                        outputs = current
                        player = id
                    }
                    nextProbe = now + (current?.isEmpty == true ? 0.5 : 2)
                }
                if outputs?.isEmpty != true {
                    beatMonitor.ensureStarted(processes: outputs, now: now)
                }
                if let liveBands = beatMonitor.sampleBands(now: now) {
                    approach(liveBands)
                    return
                }
                if isolated {
                    approach([0,0,0,0,0])
                    return
                }
            } else {
                beatMonitor.stop()
            }
        }

        // In the collapsed pill, playback position can arrive only once per second.
        let rate = state.playbackRate > 0 ? state.playbackRate : 1
        let position = samplePosition + min(1.2, max(0, now - sampleDate)) * rate
        let bpm = (35...250).contains(tempo) ? tempo : 112
        let beat = position * (bpm / 120)

        let targets = (0..<5).map { i -> CGFloat in
            let subPhase: Double
            let decayRate: Double
            switch i {
            case 0:
                // Kick / sub-bass pulse on every downbeat.
                subPhase = beat.truncatingRemainder(dividingBy: 1.0)
                decayRate = 4.0
            case 1:
                // Punchy bass groove.
                subPhase = (beat + 0.08).truncatingRemainder(dividingBy: 1.0)
                decayRate = 3.4
            case 2:
                // Core beat & vocal swell.
                let half = (beat * 0.5).truncatingRemainder(dividingBy: 1.0)
                let swell = 0.28 + 0.22 * (0.5 + 0.5 * cos(half * 2 * .pi))
                let hit = exp(-3.0 * beat.truncatingRemainder(dividingBy: 1.0))
                return CGFloat(min(0.95, swell + 0.44 * hit))
            case 3:
                // Snare backbeat accent.
                subPhase = (beat * 0.5 + 0.5).truncatingRemainder(dividingBy: 1.0)
                decayRate = 3.8
            default:
                // Crisp eighth-note hi-hat shimmer.
                subPhase = (beat * 2.0).truncatingRemainder(dividingBy: 1.0)
                decayRate = 4.6
            }
            let normalized = subPhase < 0 ? subPhase + 1.0 : subPhase
            let punch = exp(-decayRate * normalized)
            let floorGlow = 0.14 + 0.08 * sin((beat * 0.35 + Double(i) * 0.28) * 2 * .pi)
            return CGFloat(min(0.96, max(0.12, floorGlow + 0.72 * punch)))
        }

        approach(targets)
    }
}

struct LiveWaveform: View {
    @ObservedObject var levels: MusicLevels
    var body: some View { WaveformView(bars: levels.bars) }
}

struct WaveformView: View {
    // Interpolate five frequency bands into six tapered capsules.
    static func barHeight(_ index: Int, bars: [CGFloat], width: CGFloat, height: CGFloat) -> CGFloat {
        let shape: [CGFloat] = [0.34, 0.68, 1, 0.95, 0.66, 0.33]
        let x = CGFloat(index) * 0.8
        let low = Int(x)
        let value = bars[low] + (bars[min(4, low + 1)] - bars[low]) * (x - CGFloat(low))
        let envelope = 0.68 * value + 0.32 * (bars.max() ?? 0)
        let level = max(0, min(1, (envelope - 0.08) / 0.92))
        return width + (height - width) * shape[index] * level
    }

    let bars: [CGFloat]
    var height: CGFloat = 21
    var width: CGFloat = 2.6
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        HStack(spacing: width * 0.8) {
            ForEach(0..<6) { i in
                let values = reduce ? [CGFloat](repeating: 0.65, count: 5) : bars
                Capsule().fill(.white.opacity(0.76))
                    .frame(width: width, height: Self.barHeight(i, bars: values, width: width, height: height))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}
