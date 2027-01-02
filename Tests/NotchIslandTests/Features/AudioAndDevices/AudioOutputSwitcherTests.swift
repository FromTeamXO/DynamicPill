import CoreAudio
import Foundation
import os
import Testing
@testable import NotchIsland

@Suite("AudioOutputSwitcher")
@MainActor
struct AudioOutputSwitcherTests {
    @Test("AudioOutputSwitcher refreshes devices and updates default via injected closures")
    func audioOutputSwitcherInjected() {
        let speakers = AudioOutputDevice(
            id: 10,
            uid: "builtin-speakers",
            name: "MacBook Pro Speakers",
            transportType: kAudioDeviceTransportTypeBuiltIn,
            isDefault: true
        )
        let airPods = AudioOutputDevice(
            id: 20,
            uid: "airpods-pro",
            name: "AirPods Pro",
            transportType: kAudioDeviceTransportTypeBluetooth,
            isDefault: false
        )
        let setCalls = OSAllocatedUnfairLock(initialState: (ids: [AudioDeviceID](), allowSet: true))

        let switcher = AudioOutputSwitcher(
            deviceProvider: { ([speakers, airPods], speakers.id) },
            defaultSetter: { id in
                setCalls.withLock { s in
                    s.ids.append(id)
                    return s.allowSet
                }
            }
        )

        switcher.refresh()
        #expect(switcher.devices.count == 2)
        #expect(switcher.defaultDeviceID == 10)
        #expect(speakers.symbol == "laptopcomputer")
        #expect(airPods.symbol == "airpodspro")

        #expect(switcher.select(airPods) == true)
        #expect(switcher.defaultDeviceID == 20)
        #expect(switcher.devices.first(where: { $0.id == 20 })?.isDefault == true)
        #expect(switcher.devices.first(where: { $0.id == 10 })?.isDefault == false)

        // Failed setter leaves previous default intact
        setCalls.withLock { $0.allowSet = false }
        #expect(switcher.select(speakers) == false)
        #expect(switcher.defaultDeviceID == 20)
        #expect(setCalls.withLock { $0.ids } == [20, 10])
    }
}
