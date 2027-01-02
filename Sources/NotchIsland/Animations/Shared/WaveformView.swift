import SwiftUI

// Drive both displays smoothly with live speaker-beat analysis when permitted,
// or an expressive beat-envelope curve synced to track tempo.
@MainActor final class MusicLevels: ObservableObject {
    @Published private(set) var bars: [CGFloat] = [0,0,0,0,0,0]
    private var previousTick: Double?
    private var sampleDate = 0.0
    private var samplePosition = -1.0
    private var previousTitle = ""
    private var player = ""
    private var outputs: [UInt32]?
    private var nextProbe = 0.0
    private let beatMonitor: AudioBeatMonitor?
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
        if liveAudio {
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification,
                object: defaults,
                queue: nil
            ) { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.allowPlaybackAnalysis = self.defaults.bool(forKey: "allowPlaybackAnalysis")
                    }
                } else {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.allowPlaybackAnalysis = self.defaults.bool(forKey: "allowPlaybackAnalysis")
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
        nextProbe = 0
        samplePosition = -1
        previousTick = nil
        beatMonitor?.stop()
        if bars.contains(where: { $0 != 0 }) { bars = [0,0,0,0,0,0] }
    }

    func tick(_ state: NowPlayingState, hovering: Bool = false, tempo: Double,
              now: Double = ProcessInfo.processInfo.systemUptime) {
        guard state.isPlaying, state.hasMedia else { reset(); return }
        // Opening the player alone must never keep a live audio tap running.
        let live = hovering && allowPlaybackAnalysis
        if state.elapsedTime != samplePosition || previousTitle != state.title {
            samplePosition = state.elapsedTime
            sampleDate = now
            previousTitle = state.title
        }

        // Preserve the same rise and fall times across refresh rates and
        // uneven run-loop intervals. The visual rhythm stays tied to playback.
        let dt = min(0.10, max(0, now - (previousTick ?? (now - 1.0 / 30))))
        previousTick = now
        let rise = 1 - exp(-dt / (live ? 0.032 : 0.065))
        let fall = 1 - exp(-dt / (live ? 0.095 : 0.14))
        func approach(_ targets: [CGFloat]) {
            // The two low bands move independently. Share a little of the
            // upper spectrum's envelope across the other four bars.
            let shared = targets[2...5].reduce(0, +) / 4
            let next = zip(bars, targets).enumerated().map { index, pair in
                let (current, raw) = pair
                let target = index < 2 ? raw : raw * 0.48 + shared * 0.52
                let sustain = live && (index == 2 || index == 3 || index == 5)
                let release = sustain ? 1 - exp(-dt / 0.16) : fall
                return current + (target - current) * (target > current ? rise : release)
            }
            if next != bars { bars = next }
        }

        if let beatMonitor {
            if live {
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
                    approach([0,0,0,0,0,0])
                    return
                }
            } else {
                beatMonitor.stop()
                nextProbe = 0
            }
        }

        // In the collapsed pill, playback position can arrive only once per second.
        let rate = state.playbackRate > 0 ? state.playbackRate : 1
        let position = samplePosition + min(1.2, max(0, now - sampleDate)) * rate
        let bpm = (35...250).contains(tempo) ? tempo : 112
        // Zero-permission playback-timed groove engine: no mic, no audio tap, no purple dot.
        let groove = Self.trackGroove(title: state.title, artist: state.artist)
        let beats = position * (bpm / 60.0)
        let phase = beats * 2.0 * Double.pi
        let barPhase = phase * 0.25

        // Natural song energy arc: gentle intro rise + 16/32-beat chorus swell.
        let intro = min(1.0, max(0.58, position / 12.0))
        let phrase = 0.84 + 0.16 * sin(beats * (Double.pi / 16.0) + groove.phraseOffset)
        let energy = intro * phrase

        // BPM-adaptive rhythmic feel.
        let kickSharpness: Double = bpm < 92 ? 2.5 : (bpm > 124 ? 5.2 : 3.8)
        let hatRate: Double = bpm > 124 ? 2.0 : (groove.hatDoubleTime ? 2.0 : 1.0)
        let kick = pow(max(0.0, cos(phase * 0.5 + groove.kickShift)), kickSharpness)
        let snare = pow(max(0.0, sin(phase * 0.5 + Double.pi * 0.5)), 4.5) * (bpm < 92 ? 0.55 : 1.0)
        let bass = pow(max(0.0, sin(phase * 0.75 + groove.bassOffset)), 3.0)
        let hat = pow(max(0.0, sin(phase * hatRate + groove.hatOffset)), 5.0)
        let swell = 0.34 + 0.16 * sin(barPhase + groove.phraseOffset) + 0.10 * sin(phase * 0.87 + groove.bassOffset)

        let raw: [Double] = [
            (0.24 + 0.56 * kick * groove.lowBias + 0.10 * sin(phase * 0.37)) * energy,
            (0.26 + 0.44 * bass + 0.18 * kick + 0.08 * cos(phase * 0.63)) * energy,
            (swell + 0.26 * snare + 0.14 * cos(phase * 1.15 + groove.midOffset)) * energy,
            (swell + 0.22 * snare + 0.18 * sin(phase * 1.45 + groove.midOffset)) * energy,
            (0.24 + 0.28 * swell + 0.30 * hat + 0.12 * cos(phase * 2.0 + groove.hatOffset)) * energy,
            (0.18 + 0.22 * swell + 0.36 * hat * groove.highBias + 0.10 * sin(phase * 2.5)) * energy
        ]
        approach(raw.map { CGFloat(min(1.0, max(0.08, $0))) })
    }

    private struct GrooveProfile {
        let phraseOffset: Double
        let kickShift: Double
        let bassOffset: Double
        let midOffset: Double
        let hatOffset: Double
        let lowBias: Double
        let highBias: Double
        let hatDoubleTime: Bool
    }

    private static func trackGroove(title: String, artist: String) -> GrooveProfile {
        // Fast allocation-free FNV-1a hash so every song has its own unique dance feel.
        var hash: UInt64 = 14695981039346656037
        for byte in title.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        hash ^= 0x9e3779b97f4a7c15
        for byte in artist.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        func unit(_ shift: UInt64) -> Double {
            Double((hash >> shift) & 0xff) / 255.0
        }
        return GrooveProfile(
            phraseOffset: unit(0) * Double.pi * 2.0,
            kickShift: (unit(8) - 0.5) * 0.28,
            bassOffset: unit(16) * Double.pi * 2.0,
            midOffset: unit(24) * Double.pi * 2.0,
            hatOffset: unit(32) * Double.pi * 2.0,
            lowBias: 0.88 + unit(40) * 0.26,
            highBias: 0.82 + unit(48) * 0.34,
            hatDoubleTime: (hash & (1 << 56)) != 0
        )
    }
}

struct LiveWaveform: View {
    @ObservedObject var levels: MusicLevels
    var body: some View { WaveformView(bars: levels.bars) }
}

struct WaveformView: View {
    // Each live frequency band drives its own capsule.
    static func barHeight(_ index: Int, bars: [CGFloat], width: CGFloat, height: CGFloat) -> CGFloat {
        let shape: [CGFloat] = [0.69, 0.82, 1, 0.78, 0.75, 0.62]
        let x = CGFloat(index) * CGFloat(bars.count - 1) / 5
        let low = Int(x)
        let value = bars[low] + (bars[min(bars.count - 1, low + 1)] - bars[low]) * (x - CGFloat(low))
        let envelope = value
        let level = max(0, min(1, (envelope - 0.08) / 0.92))
        return width + (height - width) * shape[index] * level
    }

    // Compact menu-bar profile, measured separately from the expanded player.
    static func compactHeight(_ index: Int, bars: [CGFloat]) -> CGFloat {
        let width: CGFloat = 1.6
        guard bars.count == 6 else { return width }
        let profile: [CGFloat] = [0.67, 0.77, 1, 0.72, 0.58, 0.55]
        let group = index < 2 ? 0..<2 : 2..<6
        let mean = bars[group].reduce(0, +) / CGFloat(group.count)
        let amplitude = min(1, max(0, 0.72 * bars[index] + 0.28 * mean))
        let level = min(1, max(0, (amplitude - 0.18) / 0.82))
        return width + 11.4 * profile[index] * level * (0.55 + 0.45 * level)
    }

    let bars: [CGFloat]
    var compact = false
    var height: CGFloat = 15
    var width: CGFloat = 2.2
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        HStack(spacing: width * 0.8) {
            ForEach(0..<6) { i in
                let values = reduce ? [CGFloat](repeating: 0.65, count: 6) : bars
                Capsule().fill(.white.opacity(compact ? 0.58 : 0.76))
                    .frame(width: width, height: compact ? Self.compactHeight(i, bars: values) : Self.barHeight(i, bars: values, width: width, height: height))
            }
        }.frame(height: height).accessibilityHidden(true)
    }
}
