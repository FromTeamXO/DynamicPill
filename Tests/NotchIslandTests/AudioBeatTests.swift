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
                        guard bands.count == 5,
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
        #expect(bassBands.count == 5)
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
        #expect(analyzer.analyze(samples: [0.1, 0.2], sampleRate: Self.sampleRate) == [0, 0, 0, 0, 0])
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

@Test func microphoneSamplesDriveBarsAndExpire() {
    let meter = AudioBeatMonitor()
    let samples = (0..<1024).map { Float(sin(Double($0) * 0.2)) }
    samples.withUnsafeBufferPointer { meter.ingest(samples: $0, sampleRate: 44100) }
    let bands = meter.sampleBands()
    #expect(bands?.count == 5)
    #expect(bands?.contains(where: { $0 > 0 }) == true)
    #expect(meter.sampleBands(now: ProcessInfo.processInfo.systemUptime + 1) == nil)
}
