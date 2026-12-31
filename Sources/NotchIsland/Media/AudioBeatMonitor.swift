import Accelerate
import CoreAudio
import Foundation
import os

/// Captures system playback audio via CoreAudio Process Taps (macOS 14.2+)
/// when permitted, or provides pure spectral analysis of sample buffers for tests.
final class AudioBeatMonitor: Sendable {
    private static let fftSize = 1024
    private static let log2N: vDSP_Length = 10
    private static let halfN = fftSize / 2

    private struct BufferState: Sendable {
        var ring = [Float](repeating: 0, count: AudioBeatMonitor.fftSize)
        var writeIndex = 0
        var lastNonZeroTime: Double = -100
        var sampleRate: Double = 48_000
    }

    private struct LifecycleState: Sendable {
        var tapID: AudioObjectID = kAudioObjectUnknown
        var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
        var ioProcID: AudioDeviceIOProcID?
        var started = false
        var isStarting = false
        var generation: UInt64 = 0
        var lastAttemptTime: Double = -100
    }

    private let lock = OSAllocatedUnfairLock(initialState: BufferState())
    private let lifecycleLock = OSAllocatedUnfairLock(initialState: LifecycleState())
    private let analyzer = SpectralBeatAnalyzer()

    func ensureStarted(processes: [AudioObjectID]? = nil, now: Double = ProcessInfo.processInfo.systemUptime) {
        let startGeneration: UInt64? = lifecycleLock.withLock { state in
            guard !state.started, !state.isStarting, now - state.lastAttemptTime > 5 else {
                return nil
            }
            state.lastAttemptTime = now
            state.isStarting = true
            return state.generation
        }
        guard let startGeneration else { return }
        if #available(macOS 14.2, *) {
            startProcessTap(expectedGeneration: startGeneration, processes: processes)
        } else {
            lifecycleLock.withLock { state in
                state.isStarting = false
            }
        }
    }

    func stop() {
        let resources: (tapID: AudioObjectID, aggregateDeviceID: AudioObjectID, ioProcID: AudioDeviceIOProcID?)? =
            lifecycleLock.withLock { state in
                if state.isStarting {
                    state.generation &+= 1
                }
                let hasResources = state.started || state.ioProcID != nil || state.tapID != kAudioObjectUnknown || state.aggregateDeviceID != kAudioObjectUnknown
                guard hasResources else { return nil }
                let snapshot = (state.tapID, state.aggregateDeviceID, state.ioProcID)
                state.tapID = kAudioObjectUnknown
                state.aggregateDeviceID = kAudioObjectUnknown
                state.ioProcID = nil
                state.lastAttemptTime = -100
                state.started = false
                return snapshot
            }
        guard let resources else { return }
        // Destroy CoreAudio objects outside both locks so tearing down the IOProc cannot
        // deadlock with ingest(samples:) acquiring `lock` on the real-time audio thread.
        destroyTapResources(tapID: resources.tapID,
                            aggregateDeviceID: resources.aggregateDeviceID,
                            ioProcID: resources.ioProcID)
        resetBufferAndAnalyzer()
    }

    deinit {
        stop()
    }

    private func destroyTapResources(tapID: AudioObjectID,
                                     aggregateDeviceID: AudioObjectID,
                                     ioProcID: AudioDeviceIOProcID?) {
        if let proc = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateDeviceID, proc)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, proc)
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
        }
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) {
                AudioHardwareDestroyProcessTap(tapID)
            }
        }
    }

    private func resetBufferAndAnalyzer() {
        lock.withLock { state in
            for i in state.ring.indices {
                state.ring[i] = 0
            }
            state.writeIndex = 0
            state.lastNonZeroTime = -100
        }
        analyzer.reset()
    }

    @available(macOS 14.2, *)
    private func startProcessTap(expectedGeneration: UInt64, processes: [AudioObjectID]?) {
        var committed = false
        defer {
            if !committed {
                lifecycleLock.withLock { state in
                    state.isStarting = false
                }
            }
        }

        let tapDesc: CATapDescription
        if let processes {
            guard !processes.isEmpty else { return }
            tapDesc = CATapDescription(monoMixdownOfProcesses: processes)
        } else {
            tapDesc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        }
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

        guard lifecycleLock.withLock({ $0.generation == expectedGeneration }) else {
            AudioDeviceDestroyIOProcID(deviceID, procID)
            AudioHardwareDestroyAggregateDevice(deviceID)
            AudioHardwareDestroyProcessTap(createdTap)
            return
        }

        let resolvedRate = sampleRate
        lock.withLock { state in
            state.sampleRate = resolvedRate
        }

        guard AudioDeviceStart(deviceID, procID) == noErr else {
            AudioDeviceDestroyIOProcID(deviceID, procID)
            AudioHardwareDestroyAggregateDevice(deviceID)
            AudioHardwareDestroyProcessTap(createdTap)
            return
        }

        let finalTap = createdTap
        let finalDevice = deviceID
        let accepted = lifecycleLock.withLock { state -> Bool in
            state.isStarting = false
            guard state.generation == expectedGeneration else {
                return false
            }
            state.tapID = finalTap
            state.aggregateDeviceID = finalDevice
            state.ioProcID = procID
            state.started = true
            return true
        }
        committed = true
        if !accepted {
            destroyTapResources(tapID: finalTap, aggregateDeviceID: finalDevice, ioProcID: procID)
            let shouldReset = lifecycleLock.withLock { !$0.started && !$0.isStarting }
            if shouldReset {
                resetBufferAndAnalyzer()
            }
        }
    }

    func ingest(samples: UnsafeBufferPointer<Float>, sampleRate: Double? = nil) {
        let count = samples.count
        guard count > 0 else { return }
        var peak: Float = 0
        for s in samples {
            let a = abs(s)
            if a > peak { peak = a }
        }
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLockUnchecked { state in
            if let sampleRate { state.sampleRate = sampleRate }
            let ringCount = state.ring.count
            let start = max(0, count - ringCount)
            var idx = state.writeIndex
            for i in start..<count {
                state.ring[idx] = samples[i] * (sampleRate == nil ? 1 : 16)
                idx = (idx + 1) % ringCount
            }
            state.writeIndex = idx
            if peak > (sampleRate == nil ? 0.00025 : 0.00008) {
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

/// Computes six beat-reactive frequency-band levels from PCM audio frames.
final class SpectralBeatAnalyzer: @unchecked Sendable {
    private static let fftSize = 1024
    private static let halfN = fftSize / 2
    private static let bandRanges: [(Double, Double, Float)] = [
        (35, 130, 0.85),      // Kick and bass
        (130, 350, 1.0),      // Lower harmonics
        (350, 1200, 1.45),    // Vocal body and instruments
        (1200, 3400, 2.0),    // Vocal presence
        (3400, 7500, 2.6),    // Percussion and consonants
        (7500, 16000, 3.2)    // Cymbals and high-frequency detail
    ]

    private struct State: Sendable {
        var previous = [Float](repeating: 0, count: 6)
        var energyAvg = [Float](repeating: 0.008, count: 6)
        var peaks = [Float](repeating: 0.02, count: 6)
        var agcPeak: Float = 0.04
    }

    // `window` and `fftSetup` are immutable after `init()` and only destroyed in `deinit`.
    // Accelerate FFT execution requires only read-only access to `fftSetup`, and all scratch
    // buffers in `analyze` are local per call. Mutable smoothing state is guarded by `stateLock`.
    private let window: [Float]
    private let fftSetup: FFTSetup?
    private let stateLock = OSAllocatedUnfairLock(initialState: State())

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
        stateLock.withLock { state in
            for i in state.energyAvg.indices {
                state.peaks[i] = 0.02
                state.previous[i] = 0
                state.energyAvg[i] = 0.008
            }
            state.agcPeak = 0.04
        }
    }

    func analyze(samples: [Float], sampleRate: Double) -> [CGFloat] {
        guard samples.count == Self.fftSize, let fftSetup else { return [0, 0, 0, 0, 0, 0] }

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

        var rawBands = [Float](repeating: 0, count: 6)
        for (bandIndex, range) in Self.bandRanges.enumerated() {
            let lowBin = max(1, Int(floor(range.0 / hzPerBin)))
            let highBin = min(Self.halfN - 1, max(lowBin, Int(ceil(range.1 / hzPerBin))))
            var sum: Float = 0
            guard lowBin <= highBin else { continue }
            for k in lowBin...highBin { sum += mags[k] }
            let mean = (sum / Float(highBin - lowBin + 1)) * normScale
            rawBands[bandIndex] = sqrt(max(0, mean)) * range.2
        }

        let bands = rawBands
        let frameMax = bands.max() ?? 0
        return stateLock.withLock { state in
            let nextPeak = max(0.012, max(frameMax, state.agcPeak * 0.985))
            state.agcPeak = nextPeak

            return (0..<6).map { i in
                let energy = bands[i]
                let avg = state.energyAvg[i] * 0.88 + energy * 0.12
                state.energyAvg[i] = avg
                // Preserve quieter layers beneath the bass while keeping a shared noise floor.
                let peak = max(energy, state.peaks[i] * 0.975, nextPeak * 0.065, 0.001)
                state.peaks[i] = peak
                let normalized = 0.75 * energy / peak + 0.25 * energy / nextPeak
                // Emphasize sudden increases without holding sustained notes at full height.
                let flux = max(0, energy - state.previous[i])
                state.previous[i] = energy
                let onsetBoost = min(0.45, flux / max(avg, peak * 0.25) * (i == 0 || i == 4 ? 0.24 : 0.09))
                let shaped = min(1.0, pow(normalized, 0.85) * 0.78 + onsetBoost)
                return CGFloat(min(1.0, max(0.08, shaped)))
            }
        }
    }
}
