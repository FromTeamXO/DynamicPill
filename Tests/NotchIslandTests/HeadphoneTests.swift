import AppKit
import Testing
@testable import NotchIsland

@MainActor
struct HeadphoneTests {
    private func reading(_ fields: String) -> HeadphoneConnection? {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"Buds":{\#(fields)}}]}]}"#
        return HeadphoneConnection.reading(Data(json.utf8), name:"Buds", uid:"output")
    }

    @Test func chargeAndEarbuds() {
        #expect(reading(#""device_batteryLevelMain":"83%""#)?.battery == 83)
        #expect(reading(#""device_batteryLevel":0"#)?.battery == 0)
        #expect(reading(#""device_batteryLevelLeft":"68%", "device_batteryLevelRight":"74%", "device_batteryLevelCase":"12%""#)?.battery == 68)
        #expect(reading(#""device_batteryLevelCase":"90%""#)?.battery == nil)
        #expect(reading(#""device_batteryLevelMain":"255%""#)?.battery == nil)
    }

    @Test func mainAndCase() {
        let value = reading(#""device_batteryLevelMain":"68%", "device_batteryLevelCase":"12%""#)
        #expect(value?.battery == 68)
        #expect(value?.details?.enclosure == 12)
    }

    @Test func matchOnlyConnectedDevice() {
        let data = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Buds":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelMain":"45%"}},{"Buds":{"device_batteryLevelMain":"70%"}}]}]}"#.utf8)
        #expect(HeadphoneConnection.reading(data, name:"Buds", uid:"unknown") == nil)
        #expect(HeadphoneConnection.reading(data, name:"Buds", uid:"aa-bb-cc-dd-ee-ff:output")?.battery == 45)
        #expect(HeadphoneConnection.reading(data, name:"Other", uid:"unknown") == nil)
    }

    @Test func badgeFitsAndRestoresPlayback() throws {
        let media = MediaRemoteController(observeSystem:false)
        let model = ActivityModel(defaults:nil, trayDirectory:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),media:media)
        media.playerEvent(id:PlaybackDeck.spotify,name:"Spotify",status:"Playing",title:"Fixture",artist:"Band",duration:90)
        model.refresh()
        let original = model.compact
        for battery: Int? in [nil,100,8] {
            model.showConnection(.init(name:"Long Bluetooth Headphone Name", battery:battery))
            #expect(model.compact.changesPresentation(from:original))
            #expect(!model.compact.isIdle)
            let pill = ActivityPill(state:model.compact,height:26)
            let image = try #require(pill.fitted(to:204).image())
            #expect(image.size.width <= 204)
            let icon = try #require(pill.iconLayout(available:60).image())
            #expect(icon.size.width <= 60)
        }
        model.showConnection(nil)
        #expect(model.compact.title == original.title)
        #expect(model.compact.headphone == nil)
    }
}

extension HeadphoneTests {
    @Test func earbudsShowActualNameAndLowBatteryAtTwenty() throws {
        let data = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Sam’s Buds FE":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelMain":"20%"}}]}]}"#.utf8)
        let buds = try #require(HeadphoneConnection.reading(data, name:"Galaxy Buds FE", uid:"aa-bb-cc-dd-ee-ff:output"))
        #expect(buds.name == "Sam’s Buds FE")
        #expect(buds.symbol == "airpodspro")
        #expect(NSImage(systemSymbolName: buds.symbol, accessibilityDescription:nil) != nil)
        #expect(buds.lowBattery)
        #expect(HeadphoneConnection(name:"Buds", battery:0).lowBattery)
        #expect(!HeadphoneConnection(name:"Buds", battery:21).lowBattery)
        #expect(!HeadphoneConnection(name:"Buds", battery:nil).lowBattery)
        let pill = ActivityPill(state:PillState(headphone:buds),height:26)
        let image = try #require(pill.fitted(to:204).image())
        #expect(image.size.width <= 204)
    }
}
