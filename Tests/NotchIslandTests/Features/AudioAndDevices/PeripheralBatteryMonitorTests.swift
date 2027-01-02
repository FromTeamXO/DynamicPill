import Foundation
import os
import Testing
@testable import NotchIsland

@Suite("PeripheralBatteryMonitor")
@MainActor
struct PeripheralBatteryMonitorTests {
    @Test("PeripheralBatteryMonitor parses Magic devices, filters invalid entries, and dedupes IDs")
    func peripheralBatteryParsing() {
        let entries: [[String: Any]] = [
            ["Product": "Magic Mouse", "BatteryPercent": 42, "SerialNumber": "MM-1"],
            ["Product": "Magic Mouse Duplicate", "BatteryPercent": 40, "SerialNumber": "MM-1"],
            ["Product": "Magic Keyboard", "BatteryPercent": 88, "DeviceAddress": "AA-BB-CC"],
            ["Product": "Magic Trackpad", "BatteryPercent": 15, "Address": "DD-EE-FF"],
            ["Product": "Custom Sensor", "BatteryPercent": 50],
            ["Product": "Out Of Range High", "BatteryPercent": 105, "SerialNumber": "BAD-1"],
            ["Product": "Out Of Range Low", "BatteryPercent": -5, "SerialNumber": "BAD-2"],
            ["Product": "   ", "BatteryPercent": 50, "SerialNumber": "BAD-3"],
            ["Product": "Missing Percent", "SerialNumber": "BAD-4"],
        ]

        let parsed = PeripheralBatteryMonitor.parseDevices(from: entries)
        #expect(parsed.count == 4)
        #expect(parsed.map(\.name) == ["Custom Sensor", "Magic Keyboard", "Magic Mouse", "Magic Trackpad"])
        #expect(parsed[0].kind == .other)
        #expect(parsed[1].kind == .keyboard)
        #expect(parsed[2].kind == .mouse)
        #expect(parsed[3].kind == .trackpad)
        #expect(parsed[2].percentage == 42)
    }

    @Test("PeripheralBatteryMonitor low-battery dedupe and +5 hysteresis reset")
    func peripheralBatteryHysteresis() {
        let percent = OSAllocatedUnfairLock(initialState: 18)
        let monitor = PeripheralBatteryMonitor(entriesProvider: {
            [["Product": "Magic Mouse", "BatteryPercent": percent.withLock { $0 }, "SerialNumber": "MM-1"]]
        })
        monitor.lowThreshold = 20

        // First drop <= 20 fires alert
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.count == 1)
        #expect(monitor.lowBatteryAlerts[0].percentage == 18)

        // Repeated refresh while still low does not re-alert
        percent.withLock { $0 = 16 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)

        // Recovering to 25 (<= lowThreshold + 5) does not reset alert latch
        percent.withLock { $0 = 25 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)
        percent.withLock { $0 = 19 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)

        // Recovering to 26 (> lowThreshold + 5) resets alert latch so a new drop alerts again
        percent.withLock { $0 = 26 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.isEmpty)
        percent.withLock { $0 = 15 }
        monitor.refresh()
        #expect(monitor.lowBatteryAlerts.count == 1)
        #expect(monitor.lowBatteryAlerts[0].percentage == 15)

        // Threshold clamping
        monitor.lowThreshold = 1
        #expect(monitor.lowThreshold == 5)
        monitor.lowThreshold = 99
        #expect(monitor.lowThreshold == 50)
    }
}
