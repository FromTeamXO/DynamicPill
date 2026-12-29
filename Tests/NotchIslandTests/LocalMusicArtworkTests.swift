import Testing
@testable import NotchIsland

@Test func cachedArtworkRequiresMatchingEdition() {
    let item: [String: Any] = ["name": "Song", "artistName": "Band", "albumName": "Live",
        "artwork": ["url": "https://is1-ssl.mzstatic.com/image/thumb/Music/unique/{w}x{h}.jpg"]]
    let json = ["data": [["attributes": item]]]
    #expect(LocalMusicArtwork.match(json, title: "Song", artist: "Band", album: "Live") == "/image/thumb/Music/unique")
    #expect(LocalMusicArtwork.match(json, title: "Song", artist: "Band", album: "Studio") == nil)
    #expect(LocalMusicArtwork.match(json, title: "Song", artist: "Other", album: "Live") == nil)
}
