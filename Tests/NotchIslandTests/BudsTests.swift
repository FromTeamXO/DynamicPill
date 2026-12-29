import Testing
@testable import NotchIsland

@Test func budsStatus() {
    var frame: [UInt8] = [253,11,16,97,1,0,82,19,0,0,0,54,28,19,221]
    var bytes = Array(frame.prefix(7))
    #expect(BudsLevels.consume(&bytes) == nil)
    bytes += frame.dropFirst(7)
    let sample = BudsLevels.consume(&bytes)
    #expect(sample == BudsLevels(left: 82, right: 19, enclosure: 54))
    #expect(sample?.lowest == 19)
    frame[11] = 255
    bytes = frame
    #expect(BudsLevels.consume(&bytes) == nil)
    bytes = [0,1] + frame.prefix(12) + [121,91,221]
    #expect(BudsLevels.consume(&bytes) == BudsLevels(left: 82, right: 19, enclosure: nil))
}
