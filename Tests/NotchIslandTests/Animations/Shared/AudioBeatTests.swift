import Foundation
import Testing
@testable import NotchIsland

struct AudioBeatTests {
    private static let sampleRate = 48_000.0
    private static let fftSize = 1024

    private static func sine(frequency: Double, amplitude: Float = 0.8) -> [Float] {
        (0..<fftSize).map { i in
            Float(sin(2.0 * .pi * frequency * Double(i) / sampleRate)) * amplitude
        }
    }

    @Test func quieterLayersRemainVisibleUnderBass() {
        let analyzer = SpectralBeatAnalyzer()
        let bass = Self.sine(frequency: 93.75, amplitude: 0.65)
        let voice = Self.sine(frequency: 750, amplitude: 0.075)
        let air = Self.sine(frequency: 10500, amplitude: 0.045)
        let mix = bass.indices.map { bass[$0] + voice[$0] + air[$0] }
        let baseline = analyzer.analyze(samples: bass, sampleRate: Self.sampleRate)
        var result = baseline
        for _ in 0..<30 { result = analyzer.analyze(samples: mix, sampleRate: Self.sampleRate) }
        #expect(result[0] > 0.5)
        #expect(result[2] > baseline[2] + 0.2)
        #expect(result[5] > baseline[5] + 0.15)
    }

    @Test func spectralBeatAnalyzerConcurrentAnalyzeAndReset() async {
        let analyzer = SpectralBeatAnalyzer()
        let signals: [[Float]] = [
            Self.sine(frequency: 80),
            Self.sine(frequency: 500),
            Self.sine(frequency: 5000),
            [Float](repeating: 0, count: Self.fftSize)
        ]

        let minBand = CGFloat(Float(0.08))
        let invalidBands = await withTaskGroup(of: [CGFloat]?.self, returning: [CGFloat]?.self) { group in
            for worker in 0..<6 {
                group.addTask {
                    for i in 0..<150 {
                        let samples = signals[(worker + i) % signals.count]
                        let bands = analyzer.analyze(samples: samples, sampleRate: Self.sampleRate)
                        guard bands.count == 6,
                              bands.allSatisfy({ $0.isFinite && $0 >= minBand && $0 <= 1.0 }) else {
                            return bands
                        }
                    }
                    return nil
                }
            }
            for _ in 0..<2 {
                group.addTask {
                    for _ in 0..<150 {
                        analyzer.reset()
                    }
                    return nil
                }
            }
            for await result in group {
                if let result { return result }
            }
            return nil
        }

        #expect(invalidBands == nil)
        analyzer.reset()
        let bassBands = analyzer.analyze(samples: signals[0], sampleRate: Self.sampleRate)
        #expect(bassBands.count == 6)
        #expect(bassBands[0] > bassBands[4] + 0.3)
    }

    @Test func spectralBeatAnalyzerResetRestoresBaseline() {
        let baseline = SpectralBeatAnalyzer()
        let analyzer = SpectralBeatAnalyzer()
        let loudTreble = Self.sine(frequency: 5000, amplitude: 1.0)
        let bass = Self.sine(frequency: 80, amplitude: 0.4)

        for _ in 0..<20 {
            _ = analyzer.analyze(samples: loudTreble, sampleRate: Self.sampleRate)
        }
        analyzer.reset()

        let expected = baseline.analyze(samples: bass, sampleRate: Self.sampleRate)
        let actual = analyzer.analyze(samples: bass, sampleRate: Self.sampleRate)
        #expect(actual == expected)
    }

    @Test func spectralBeatAnalyzerRejectsInvalidSampleCount() {
        let analyzer = SpectralBeatAnalyzer()
        #expect(analyzer.analyze(samples: [0.1, 0.2], sampleRate: Self.sampleRate) == [0, 0, 0, 0, 0, 0])
    }

    @Test func audioBeatMonitorConcurrentSampleBandsStopAndThrottledStart() async {
        let monitor = AudioBeatMonitor()

        let allNil = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    for i in 0..<200 {
                        if monitor.sampleBands(now: Double(i) * 0.01) != nil {
                            return false
                        }
                    }
                    return true
                }
            }
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<200 {
                        monitor.stop()
                    }
                    return true
                }
            }
            // lastAttemptTime starts at -100, so now = -96 stays inside the 5s throttle
            // and exercises lifecycleLock in ensureStarted without creating a live audio tap.
            for _ in 0..<2 {
                group.addTask {
                    for _ in 0..<200 {
                        monitor.ensureStarted(now: -96)
                    }
                    return true
                }
            }
            var ok = true
            for await result in group {
                if !result { ok = false }
            }
            return ok
        }

        #expect(allNil)
        monitor.stop()
        monitor.stop()
        #expect(monitor.sampleBands(now: 0) == nil)
    }
}

@Test func audioSamplesDriveBarsAndExpire() {
    let meter = AudioBeatMonitor()
    let samples = (0..<1024).map { Float(sin(Double($0) * 0.2)) }
    samples.withUnsafeBufferPointer { meter.ingest(samples: $0, sampleRate: 44100) }
    let bands = meter.sampleBands()
    #expect(bands?.count == 6)
    #expect(bands?.contains(where: { $0 > 0 }) == true)
    #expect(meter.sampleBands(now: ProcessInfo.processInfo.systemUptime + 1) == nil)
}

@MainActor @Test func barsAnimateOutsidePillAndStopOnPause() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set(true, forKey: "allowPlaybackAnalysis")
    let levels = MusicLevels(defaults: defaults)
    var track = NowPlayingState()
    track.title = "Test"
    track.isPlaying = true
    levels.tick(track, hovering: true, tempo: 120)
    #expect(levels.bars.contains { $0 > 0 })
    levels.tick(track, hovering: false, tempo: 120, now: 1)
    let first = levels.bars
    levels.tick(track, hovering: false, tempo: 120, now: 1.2)
    #expect(first != levels.bars)
    #expect(levels.bars.allSatisfy { $0 > 0 })
    track.isPlaying = false
    levels.tick(track, hovering: false, tempo: 120)
    #expect(levels.bars.allSatisfy { $0 == 0 })
}

@MainActor @Test func compactMeterProfile() {
    let middle = (0..<6).map { WaveformView.compactHeight($0, bars: Array(repeating: 0.6, count: 6)) }
    #expect(middle[2] > middle[1] && middle[1] > middle[0])
    #expect(middle[3] > middle[4] && middle[4] > middle[5])
    #expect(WaveformView.compactHeight(2, bars: Array(repeating: 0, count: 6)) == 1.6)
    #expect(WaveformView.compactHeight(2, bars: Array(repeating: 1, count: 6)) <= 13)
}
