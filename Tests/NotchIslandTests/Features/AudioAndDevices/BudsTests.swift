import Testing
@testable import NotchIsland

@Test func budsStatus() {
    var frame: [UInt8] = [253, 11, 16, 97, 1, 0, 82, 19, 0, 0, 48, 54, 137, 22, 221]
    var bytes = Array(frame.prefix(7))
    #expect(BudsLevels.consume(&bytes) == nil)
    bytes += frame.dropFirst(7)
    let sample = BudsLevels.consume(&bytes)
    #expect(sample == BudsLevels(left: 82, right: 19, enclosure: 54))
    #expect(sample?.lowest == 19)
    frame[11] = 255
    bytes = frame
    #expect(BudsLevels.consume(&bytes) == nil)
    bytes = [0,1] + frame.prefix(12) + [236, 94, 221]
    #expect(BudsLevels.consume(&bytes) == BudsLevels(left: 82, right: 19, enclosure: nil))
}

@Test func chargingStatusFE() {
    var frame: [UInt8] = [253, 47, 16, 97, 0, 0, 85, 62, 0, 0, 3, 90, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 17, 50, 127, 221]
    #expect(BudsLevels.consume(&frame) == BudsLevels(left: 85, right: 62, enclosure: 90, charging: 17))
}

@Test func caseRequiresDockedBud() {
    var sample0: [UInt8] = [253, 11, 16, 97, 1, 0, 82, 19, 0, 0, 17, 0, 203, 117, 221]
    #expect(BudsLevels.consume(&sample0) == BudsLevels(left: 82, right: 19, enclosure: nil))
    var sample1: [UInt8] = [253, 11, 16, 97, 1, 0, 82, 19, 0, 0, 34, 80, 248, 127, 221]
    #expect(BudsLevels.consume(&sample1) == BudsLevels(left: 82, right: 19, enclosure: nil))
    var sample2: [UInt8] = [253, 11, 16, 97, 1, 0, 82, 19, 0, 0, 49, 0, 45, 115, 221]
    #expect(BudsLevels.consume(&sample2) == BudsLevels(left: 82, right: 19, enclosure: 0))
    var sample3: [UInt8] = [253, 11, 16, 97, 1, 0, 82, 19, 0, 0, 19, 101, 170, 47, 221]
    #expect(BudsLevels.consume(&sample3) == BudsLevels(left: 82, right: 19, enclosure: nil))
}
