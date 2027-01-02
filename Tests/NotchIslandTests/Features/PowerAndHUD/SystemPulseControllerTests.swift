import Foundation
import Testing
@testable import NotchIsland

@Suite("Wave 4 — SystemPulseController")
@MainActor
struct SystemPulseControllerTests {
    @Test("formatThroughput, deltaBytesPerSec, and appendSample handle edge cases safely")
    func pureHelpers() {
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 0) == "0 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 420) == "420 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 12.4 * 1024) == "12.4 KB/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 3.2 * 1024 * 1024) == "3.2 MB/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: 1.5 * 1024 * 1024 * 1024) == "1.50 GB/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: -100) == "0 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: .nan) == "0 B/s")
        #expect(SystemPulseController.formatThroughput(bytesPerSec: .infinity) == "0 B/s")

        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 3000, elapsed: 2.0) == 1000.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 5000, current: 1000, elapsed: 1.0) == 0.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 2000, elapsed: 0.0) == 0.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 2000, elapsed: -1.0) == 0.0)
        #expect(SystemPulseController.deltaBytesPerSec(previous: 1000, current: 2000, elapsed: .nan) == 0.0)

        var ring: [SystemPulseSample] = []
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        for i in 0..<(SystemPulseController.maxSamples + 5) {
            let sample = SystemPulseSample(
                timestamp: base.addingTimeInterval(Double(i)),
                cpuPercent: i,
                memoryPercent: 50,
                rxBytesPerSec: 0,
                txBytesPerSec: 0
            )
            ring = SystemPulseController.appendSample(sample, to: ring)
        }
        #expect(ring.count == SystemPulseController.maxSamples)
        #expect(ring.first?.cpuPercent == 5)
        #expect(ring.last?.cpuPercent == SystemPulseController.maxSamples + 4)
    }
}
