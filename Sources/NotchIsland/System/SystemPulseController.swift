import Darwin
import Foundation

/// Single point-in-time snapshot of CPU, RAM, and network throughput.
struct SystemPulseSample: Equatable, Sendable {
    let timestamp: Date
    let cpuPercent: Int
    let memoryPercent: Int
    let rxBytesPerSec: Double
    let txBytesPerSec: Double
}

/// On-demand Mach + `getifaddrs` system telemetry sampler (zero subprocesses, zero background polling when stopped).
@MainActor
final class SystemPulseController: ObservableObject {
    nonisolated static let maxSamples = 20

    @Published private(set) var isMonitoring: Bool = false
    @Published private(set) var latest: SystemPulseSample?
    @Published private(set) var samples: [SystemPulseSample] = []

    nonisolated(unsafe) private var monitorTask: Task<Void, Never>?

    private struct CPUTicks {
        let user: UInt64
        let system: UInt64
        let idle: UInt64
        let nice: UInt64

        var total: UInt64 { user &+ system &+ idle &+ nice }
        var busy: UInt64 { user &+ system &+ nice }
    }

    private var previousCPU: CPUTicks?
    private var previousNet: (rx: UInt64, tx: UInt64, uptime: TimeInterval)?

    init() {}

    deinit {
        monitorTask?.cancel()
        monitorTask = nil
    }

    // MARK: - Pure Helpers

    nonisolated static func formatThroughput(bytesPerSec: Double) -> String {
        guard bytesPerSec.isFinite, bytesPerSec >= 0 else { return "0 B/s" }
        if bytesPerSec < 1.0 {
            return "0 B/s"
        }
        if bytesPerSec < 1024.0 {
            return "\(Int(bytesPerSec.rounded())) B/s"
        }
        let kilobytes = bytesPerSec / 1024.0
        if kilobytes < 1024.0 {
            return String(format: "%.1f KB/s", kilobytes)
        }
        let megabytes = kilobytes / 1024.0
        if megabytes < 1024.0 {
            return String(format: "%.1f MB/s", megabytes)
        }
        let gigabytes = megabytes / 1024.0
        return String(format: "%.2f GB/s", gigabytes)
    }

    nonisolated static func deltaBytesPerSec(previous: UInt64, current: UInt64, elapsed: TimeInterval) -> Double {
        guard elapsed.isFinite, elapsed > 0, current >= previous else {
            return 0
        }
        return Double(current - previous) / elapsed
    }

    nonisolated static func appendSample(
        _ sample: SystemPulseSample,
        to existing: [SystemPulseSample],
        maxCount: Int = maxSamples
    ) -> [SystemPulseSample] {
        guard maxCount > 0 else { return [] }
        var next = existing
        next.append(sample)
        if next.count > maxCount {
            next.removeFirst(next.count - maxCount)
        }
        return next
    }

    // MARK: - Controls

    func startMonitoring(interval: TimeInterval = 1.0) {
        let clampedInterval = max(0.5, interval.isFinite ? interval : 1.0)
        if isMonitoring && monitorTask != nil {
            return
        }
        stop()
        isMonitoring = true
        sampleNow()

        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(clampedInterval))
                } catch {
                    break
                }
                guard !Task.isCancelled, let self, self.isMonitoring else { break }
                self.sampleNow()
            }
        }
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
        if isMonitoring {
            isMonitoring = false
        }
        previousCPU = nil
        previousNet = nil
    }

    func clear() {
        latest = nil
        samples.removeAll()
        previousCPU = nil
        previousNet = nil
    }

    func sampleNow() {
        let nowDate = Date()
        let nowUptime = ProcessInfo.processInfo.systemUptime

        let cpuPercent = readCPUPercent()
        let memoryPercent = readMemoryPercent()
        let (rxRate, txRate) = readNetworkRates(uptime: nowUptime)

        let sample = SystemPulseSample(
            timestamp: nowDate,
            cpuPercent: cpuPercent,
            memoryPercent: memoryPercent,
            rxBytesPerSec: rxRate,
            txBytesPerSec: txRate
        )
        latest = sample
        samples = Self.appendSample(sample, to: samples)
    }

    // MARK: - Mach & getifaddrs Collectors

    private func readCPUPercent() -> Int {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(host, HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return latest?.cpuPercent ?? 0 }

        let current = CPUTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
        defer { previousCPU = current }

        guard let prev = previousCPU else {
            let total = current.total
            guard total > 0 else { return 0 }
            let pct = (Double(current.busy) / Double(total)) * 100.0
            return min(100, max(0, Int(pct.rounded())))
        }

        let deltaTotal = current.total >= prev.total ? (current.total - prev.total) : 0
        let deltaBusy = current.busy >= prev.busy ? (current.busy - prev.busy) : 0
        guard deltaTotal > 0 else { return 0 }
        let pct = (Double(deltaBusy) / Double(deltaTotal)) * 100.0
        return min(100, max(0, Int(pct.rounded())))
    }

    private func readMemoryPercent() -> Int {
        let totalMemory = ProcessInfo.processInfo.physicalMemory
        guard totalMemory > 0 else { return 0 }

        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { return latest?.memoryPercent ?? 0 }

        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else {
            return latest?.memoryPercent ?? 0
        }

        let activeBytes = UInt64(stats.active_count) &* UInt64(pageSize)
        let wiredBytes = UInt64(stats.wire_count) &* UInt64(pageSize)
        let compressedBytes = UInt64(stats.compressor_page_count) &* UInt64(pageSize)
        let usedBytes = activeBytes &+ wiredBytes &+ compressedBytes
        let pct = (Double(min(usedBytes, totalMemory)) / Double(totalMemory)) * 100.0
        return min(100, max(0, Int(pct.rounded())))
    }

    private func readNetworkRates(uptime: TimeInterval) -> (rx: Double, tx: Double) {
        let counters = Self.readNetworkByteCounters()
        defer { previousNet = (counters.rx, counters.tx, uptime) }

        guard let prev = previousNet else {
            return (0, 0)
        }
        let elapsed = uptime - prev.uptime
        let rx = Self.deltaBytesPerSec(previous: prev.rx, current: counters.rx, elapsed: elapsed)
        let tx = Self.deltaBytesPerSec(previous: prev.tx, current: counters.tx, elapsed: elapsed)
        return (rx, tx)
    }

    nonisolated private static func readNetworkByteCounters() -> (rx: UInt64, tx: UInt64) {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else {
            return (0, 0)
        }
        defer { freeifaddrs(head) }

        var totalRX: UInt64 = 0
        var totalTX: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let entry = cursor {
            let ifa = entry.pointee
            cursor = ifa.ifa_next

            guard let addr = ifa.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_LINK),
                  let namePtr = ifa.ifa_name,
                  let dataPtr = ifa.ifa_data else {
                continue
            }

            let flags = Int32(ifa.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, !isLoopback else { continue }

            let name = String(cString: namePtr)
            guard name.hasPrefix("en") else { continue }

            let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            totalRX &+= UInt64(ifData.ifi_ibytes)
            totalTX &+= UInt64(ifData.ifi_obytes)
        }

        return (totalRX, totalTX)
    }
}
