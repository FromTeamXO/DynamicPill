import Foundation
import ImageIO

struct SpotifySnapshot: Sendable {
    let title, artist, album: String
    let position, duration: Double
    let playing: Bool
    let cover: URL?
    let date: Date

    // Resolve properties before coercing the list, or Spotify returns references (-1700).
    static let script = """
    if application id "com.spotify.client" is not running then return false
    tell application id "com.spotify.client"
        if player state is stopped then return false
        set t to current track
        set artURL to ""
        try
            set artURL to artwork url of t
        end try
        set AppleScript's text item delimiters to (ASCII character 30)
        return {(get name of t), (get artist of t), (get album of t), (get player position), (get duration of t), (player state is playing) as integer, artURL} as text
    end tell
    """

    static func read() -> SpotifySnapshot? {
        guard PlayerCommand.authorized("com.spotify.client") else { return nil }
        let start = Date()
        guard let result = try? ProcessRunner.run("/usr/bin/osascript", arguments: ["-e", script],
            timeout: 2, maxOutputBytes: 16384), result.exitCode == 0 else { return nil }
        return parse(String(decoding: result.stdout, as: UTF8.self),
                     date: start.addingTimeInterval(Date().timeIntervalSince(start) / 2))
    }

    static func parse(_ raw: String, date: Date) -> SpotifySnapshot? {
        let fields = raw.trimmingCharacters(in: .newlines).components(separatedBy: "\u{1e}")
        guard fields.count == 7, !fields[0].isEmpty,
              let time = Double(fields[3].replacingOccurrences(of: ",", with: ".")),
              let length = Double(fields[4]), (0...1e8).contains(length), (0...1e8).contains(time),
              ["0","1"].contains(fields[5]) else { return nil }
        var cover: URL?
        if var components = URLComponents(string: fields[6]),
           ["https","http"].contains(components.scheme), components.host == "i.scdn.co" {
            components.scheme = "https"
            if let url = components.url,
               url.port == nil, url.user == nil, url.password == nil, url.path.hasPrefix("/image/") {
                cover = url
            }
        }
        return SpotifySnapshot(title: fields[0], artist: fields[1], album: fields[2],
            position: time, duration: length > 10000 ? length / 1000 : length,
            playing: fields[5] == "1", cover: cover, date: date)
    }

    static func coverURLs(_ url: URL) -> [URL] {
        // Standard Spotify album images have a second, smaller rendition.
        let id = url.lastPathComponent
        guard url.host == "i.scdn.co", id.hasPrefix("ab67616d0000b273"),
              id.count == 40, id.allSatisfy({ $0.isHexDigit }) else { return [url] }
        return [url, url.deletingLastPathComponent().appendingPathComponent("ab67616d00001e02" + id.dropFirst(16))]
    }

    static func image(_ url: URL) async throws -> Data? {
        for candidate in coverURLs(url) {
            try Task.checkCancellation()
            if let data = try? await download(candidate),
               let source = CGImageSourceCreateWithData(data as CFData, nil),
               CGImageSourceGetCount(source) > 0 { return data }
        }
        return nil
    }

    private static func download(_ url: URL) async throws -> Data? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: URLRequest(url: url, timeoutInterval: 8))
        let limit = 4 * 1024 * 1024
        guard response.url?.host == url.host, (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true, response.expectedContentLength <= limit else { return nil }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { return nil }
            data.append(byte)
        }
        return data
    }
}
