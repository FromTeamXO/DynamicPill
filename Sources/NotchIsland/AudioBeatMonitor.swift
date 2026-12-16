import Accelerate
import CoreAudio
import Foundation
import os

/// Captures system playback audio via CoreAudio Process Taps (macOS 14.2+)
/// when permitted, or provides pure spectral analysis of sample buffers for tests.
final class AudioBeatMonitor: @unchecked Sendable {
    private static let fftSize = 1024
    private static let log2N: vDSP_Length = 10
    private static let halfN = fftSize / 2

    private struct BufferState {
        var ring = [Float](repeating: 0, count: AudioBeatMonitor.fftSize)
        var writeIndex = 0
        var lastNonZeroTime: Double = -100
        var sampleRate: Double = 48_000
    }

    private let lock = OSAllocatedUnfairLock(initialState: BufferState())
    private let analyzer = SpectralBeatAnalyzer()
    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var started = false
    private var lastAttemptTime: Double = -100

    func ensureStarted(now: Double = ProcessInfo.processInfo.systemUptime) {
        guard !started, now - lastAttemptTime > 5 else { return }
        lastAttemptTime = now
        if #available(macOS 14.2, *) {
            startProcessTap()
        }
    }

    func stop() {
        guard started || ioProcID != nil || tapID != kAudioObjectUnknown || aggregateDeviceID != kAudioObjectUnknown else { return }
        if let proc = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateDeviceID, proc)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, proc)
        }
        ioProcID = nil
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
        }
        aggregateDeviceID = kAudioObjectUnknown
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) {
                AudioHardwareDestroyProcessTap(tapID)
            }
        }
        tapID = kAudioObjectUnknown
        started = false
        lock.withLock { state in
            state.ring = [Float](repeating: 0, count: Self.fftSize)
            state.writeIndex = 0
            state.lastNonZeroTime = -100
        }
        analyzer.reset()
    }

    deinit {
        stop()
    }

    @available(macOS 14.2, *)
    private func startProcessTap() {
        let tapDesc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        tapDesc.name = "Dynamic Pill Beat Tap"
        tapDesc.muteBehavior = .unmuted

        var createdTap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &createdTap)
        guard tapStatus == noErr, createdTap != kAudioObjectUnknown else { return }

        var sampleRate: Double = 48_000
        var asbd = AudioStreamBasicDescription()
        var asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var formatAddress = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectGetPropertyData(createdTap, &formatAddress, 0, nil, &asbdSize, &asbd) == noErr,
           asbd.mSampleRate >= 8_000 {
            sampleRate = asbd.mSampleRate
        }

        let aggregateDict: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Dynamic Pill Audio Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapDesc.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var deviceID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(aggregateDict as CFDictionary, &deviceID)
        guard aggStatus == noErr, deviceID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(createdTap)
            return
        }

        var procID: AudioDeviceIOProcID?
        let procStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, nil) { [weak self] _, inInputData, _, _, _ in
            guard let self else { return }
            let bufferList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            guard let first = bufferList.first, let rawData = first.mData else { return }
            let frameCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            guard frameCount > 0 else { return }
            let samples = rawData.assumingMemoryBound(to: Float.self)
            self.ingest(samples: UnsafeBufferPointer(start: samples, count: frameCount))
        }
        guard procStatus == noErr, let procID else {
            AudioHardwareDestroyAggregateDevice(deviceID)
            AudioHardwareDestroyProcessTap(createdTap)
            return
        }

        guard AudioDeviceStart(deviceID, procID) == noErr else {
            AudioDeviceDestroyIOProcID(deviceID, procID)
            AudioHardwareDestroyAggregateDevice(deviceID)
            AudioHardwareDestroyProcessTap(createdTap)
            return
        }

        let resolvedRate = sampleRate
        lock.withLock { state in
            state.sampleRate = resolvedRate
        }
        tapID = createdTap
        aggregateDeviceID = deviceID
        ioProcID = procID
        started = true
    }

    private func ingest(samples: UnsafeBufferPointer<Float>) {
        let count = samples.count
        guard count > 0 else { return }
        var peak: Float = 0
        for s in samples {
            let a = abs(s)
            if a > peak { peak = a }
        }
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLockUnchecked { state in
            let ringCount = state.ring.count
            let start = max(0, count - ringCount)
            var idx = state.writeIndex
            for i in start..<count {
                state.ring[idx] = samples[i]
                idx = (idx + 1) % ringCount
            }
            state.writeIndex = idx
            if peak > 0.00025 {
                state.lastNonZeroTime = now
            }
        }
    }

    func sampleBands(now: Double = ProcessInfo.processInfo.systemUptime) -> [CGFloat]? {
        let extracted: ([Float], Double)? = lock.withLockUnchecked { state in
            guard (now - state.lastNonZeroTime) < 0.65 else { return nil }
            let n = state.ring.count
            let split = state.writeIndex
            var snapshot = [Float](repeating: 0, count: n)
            for i in 0..<n {
                snapshot[i] = state.ring[(split + i) % n]
            }
            return (snapshot, state.sampleRate)
        }
        guard let (snapshot, rate) = extracted else { return nil }
        return analyzer.analyze(samples: snapshot, sampleRate: rate)
    }
}

/// Computes 5 beat-reactive frequency-band levels from PCM audio frames.
final class SpectralBeatAnalyzer: @unchecked Sendable {
    private static let fftSize = 1024
    private static let halfN = fftSize / 2
    private static let bandRanges: [(Double, Double, Float)] = [
        (35, 110, 0.85),    // Sub-bass / 808
        (110, 260, 1.00),   // Bass / Kick punch
        (260, 950, 1.35),   // Core beat / Vocals
        (950, 2800, 1.85),  // Snare / Presence
        (2800, 8500, 2.40)  // Hi-hat / Air
    ]

    private let window: [Float]
    private let fftSetup: FFTSetup?
    private var energyAvg = [Float](repeating: 0.008, count: 5)
    private var agcPeak: Float = 0.04

    init() {
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized,
                             count: Self.fftSize, isHalfWindow: false)
        fftSetup = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    func reset() {
        energyAvg = [Float](repeating: 0.008, count: 5)
        agcPeak = 0.04
    }

    func analyze(samples: [Float], sampleRate: Double) -> [CGFloat] {
        guard samples.count == Self.fftSize, let fftSetup else { return [0, 0, 0, 0, 0] }

        var windowed = [Float](repeating: 0, count: Self.fftSize)
        vDSP.multiply(samples, window, result: &windowed)

        var real = [Float](repeating: 0, count: Self.halfN)
        var imag = [Float](repeating: 0, count: Self.halfN)
        var mags = [Float](repeating: 0, count: Self.halfN)

        real.withUnsafeMutableBufferPointer { realBuf in
            imag.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                windowed.withUnsafeBytes { rawBytes in
                    let complexes = rawBytes.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexes.baseAddress!, 2, &split, 1, vDSP_Length(Self.halfN))
                }
                vDSP_fft_zrip(fftSetup, &split, 1, 10, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(Self.halfN))
            }
        }

        let normScale: Float = 1.0 / Float(Self.fftSize * Self.fftSize)
        let hzPerBin = sampleRate / Double(Self.fftSize)

        var rawBands = [Float](repeating: 0, count: 5)
        for (bandIndex, range) in Self.bandRanges.enumerated() {
            let lowBin = max(1, Int(floor(range.0 / hzPerBin)))
            let highBin = min(Self.halfN - 1, max(lowBin, Int(ceil(range.1 / hzPerBin))))
            var sum: Float = 0
            for k in lowBin...highBin { sum += mags[k] }
            let mean = (sum / Float(highBin - lowBin + 1)) * normScale
            rawBands[bandIndex] = sqrt(max(0, mean)) * range.2
        }

        let frameMax = rawBands.max() ?? 0
        agcPeak = max(0.012, max(frameMax, agcPeak * 0.985))

        return (0..<5).map { i in
            let energy = rawBands[i]
            energyAvg[i] = energyAvg[i] * 0.88 + energy * 0.12
            let normalized = min(1.0, energy / max(agcPeak, 0.012))
            let onsetBoost = max(0, (energy / max(energyAvg[i], 0.002)) - 1.0) * 0.28
            let shaped = min(1.0, pow(normalized, 0.72) + onsetBoost)
            return CGFloat(min(1.0, max(0.08, shaped)))
        }
    }
}
