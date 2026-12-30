import AVFoundation
import AppKit

@MainActor
final class MicrophoneWaveform: ObservableObject {
    @Published private(set) var status = "Waiting for Music or Spotify"
    private func report(_ value: String) {
        if status != value { status = value }
    }

    func requestPermission() {
        let access = AVCaptureDevice.authorizationStatus(for: .audio)
        NSLog("Waveform microphone authorization %d", access.rawValue)
        switch access {
        case .notDetermined:
            guard !requested else { return }
            requested = true
            NSApp.activate(ignoringOtherApps: true)
            report("Waiting for microphone permission")
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
                Task { @MainActor in
                    NSLog("Waveform microphone granted %d", allowed ? 1 : 0)
                    self?.retryAfter = 0
                    self?.report(allowed ? "Waiting for Music or Spotify" : "Microphone access blocked")
                }
            }
        case .authorized: break
        default: report("Microphone access blocked")
        }
    }

    private var engine: AVAudioEngine?
    private var analyzer: AudioBeatMonitor?
    private var retryAfter = 0.0
    private var requested = false

    func stop() {
        guard let engine else { return }
        report("Waiting for Music or Spotify")
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        analyzer = nil
    }

    func bands(now: Double) -> [CGFloat]? {
        if engine?.isRunning != true {
            stop()
            guard now >= retryAfter else { return nil }
            retryAfter = now + 2
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
                if !requested && status != "Microphone access blocked" { requestPermission() }
                return nil
            }
            report("Microphone unavailable · retrying")
            let input = AVAudioEngine()
            let node = input.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0,
                  format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else { return nil }
            let meter = AudioBeatMonitor()
            Self.attach(node, meter)
            do { try input.start() } catch {
                node.removeTap(onBus: 0)
                return nil
            }
            engine = input
            analyzer = meter
        }
        let bands = analyzer?.sampleBands(now: now)
        report(bands == nil ? "No sound detected · try speakers" : "Live microphone signal")
        return bands
    }

    nonisolated private static func attach(_ node: AVAudioInputNode, _ meter: AudioBeatMonitor) {
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            guard let samples = buffer.floatChannelData?[0] else { return }
            meter.ingest(samples: UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)),
                         sampleRate: buffer.format.sampleRate)
        }
    }
}
