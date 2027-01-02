import Darwin
import Foundation

struct SystemStatsSnapshot: Equatable, Sendable {
    let cpuPercent: Int
    let memoryPercent: Int

    var compactLabel: String {
        "CPU \(cpuPercent)% · RAM \(memoryPercent)%"
    }
}

/// On-demand Mach CPU & RAM reader (zero timers, zero polling, zero subprocesses).
@MainActor
final class SystemStatsReader: ObservableObject {
    @Published private(set) var snapshot: SystemStatsSnapshot?

    private var previousTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var dismissTask: Task<Void, Never>?

    deinit {
        dismissTask?.cancel()
    }

    /// Reads one lightweight Mach snapshot and auto-clears it after `clearAfter` seconds.
    func sampleNow(clearAfter: TimeInterval = 6.0) {
        dismissTask?.cancel()
        let cpu = readCPUPercent()
        let memory = readMemoryPercent()
        snapshot = SystemStatsSnapshot(cpuPercent: cpu, memoryPercent: memory)
        guard clearAfter > 0 else { return }
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(clearAfter))
            guard !Task.isCancelled else { return }
            self?.snapshot = nil
        }
    }

    func clear() {
        dismissTask?.cancel()
        dismissTask = nil
        snapshot = nil
    }

    private func readCPUPercent() -> Int {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        let current = (
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )
        defer { previousTicks = current }

        let dUser: UInt64
        let dSystem: UInt64
        let dIdle: UInt64
        let dNice: UInt64
        if let prev = previousTicks {
            dUser = current.user &- prev.user
            dSystem = current.system &- prev.system
            dIdle = current.idle &- prev.idle
            dNice = current.nice &- prev.nice
        } else {
            dUser = current.user
            dSystem = current.system
            dIdle = current.idle
            dNice = current.nice
        }

        let total = dUser + dSystem + dIdle + dNice
        guard total > 0 else { return 0 }
        let busy = dUser + dSystem + dNice
        return min(100, max(0, Int((Double(busy) / Double(total) * 100.0).rounded())))
    }

    private func readMemoryPercent() -> Int {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        guard totalBytes > 0 else { return 0 }

        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, pageSize > 0 else { return 0 }

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }

        let active = UInt64(stats.active_count)
        let wired = UInt64(stats.wire_count)
        let compressed = UInt64(stats.compressor_page_count)
        let usedBytes = (active + wired + compressed) * UInt64(pageSize)
        return min(100, max(0, Int((Double(usedBytes) / Double(totalBytes) * 100.0).rounded())))
    }
}
