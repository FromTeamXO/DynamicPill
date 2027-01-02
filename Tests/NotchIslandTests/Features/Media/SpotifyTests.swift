import AppKit
import Testing
@testable import NotchIsland

@MainActor
struct SpotifyTests {
    private func snapshot(_ name: String, time: String = "8,5", playing: String = "1",
                          url: String = "https://i.scdn.co/image/fixture") throws -> SpotifySnapshot {
        try #require(SpotifySnapshot.parse([name, "Artist", "Album", time, "200000", playing, url]
            .joined(separator: "\u{1e}"), date: Date()))
    }

    @Test func spotifyPositionCorrectsRepeatAndPause() throws {
        let media = MediaRemoteController(observeSystem: false)
        media.receiveSpotify(try snapshot("A"))
        #expect(media.state.duration == 200)
        #expect(abs(media.state.elapsedTime - 8.5) < 0.5)
        media.receiveSpotify(try snapshot("A", time: "0.1"))
        #expect(media.state.elapsedTime < 1)
        media.receiveSpotify(try snapshot("A", time: "20", playing: "0"))
        #expect(media.state.elapsedTime == 20 && !media.state.isPlaying)
    }

    @Test func coverFollowsTrackAndSurvivesRepeat() throws {
        let media = MediaRemoteController(observeSystem: false)
        let a = try snapshot("A")
        #expect(a.cover != nil)
        let b = try snapshot("B", url: "https://example.org/image/b")
        #expect(b.cover == nil)
        media.receiveSpotify(a)
        media.receiveSpotify(b)
        let data = try #require(NSImage(named: NSImage.applicationIconName)?.tiffRepresentation)
        media.applySpotifyArtwork(data, key: .init(title: "A", artist: "Artist", album: "Album"))
        #expect(media.state.artwork == nil)
        media.receiveSpotify(a)
        let cover = try #require(media.state.artwork)
        media.receiveSpotify(a)
        #expect(media.state.artwork === cover)
    }

    @Test func trailingOffsetAppliesToWholeTrack() {
        let lines = LRCParser.parse("[00:01.00]A\n[00:02.00]B\n[offset:250]")
        #expect(lines.map(\.time) == [0.75, 1.75])
    }
}

extension SpotifyTests {
    @Test func smallerCoverAndAlbumFallback() throws {
        let media = MediaRemoteController(observeSystem:false)
        let a = try snapshot("A",url:"http://i.scdn.co/image/ab67616d0000b273460b137f921b16041901104a")
        let urls = SpotifySnapshot.coverURLs(try #require(a.cover))
        #expect(urls.count == 2 && urls.allSatisfy { $0.scheme == "https" && $0.host == "i.scdn.co" })
        media.receiveSpotify(a)
        media.receiveSpotify(try snapshot("B"))
        let data = try #require(NSImage(named:NSImage.applicationIconName)?.tiffRepresentation)
        media.applySpotifyArtwork(data,key:.init(title:"B",artist:"Artist",album:"Album"))
        let sibling = try #require(media.state.artwork)
        media.receiveSpotify(a)
        #expect(media.state.artwork === sibling)
        media.applySpotifyArtwork(data,key:.init(title:"A",artist:"Artist",album:"Album"))
        #expect(media.state.artwork != nil && media.state.artwork !== sibling)
    }
}
