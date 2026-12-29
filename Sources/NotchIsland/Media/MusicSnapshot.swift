import AppKit

// Run Apple events outside the UI process. Only fixed commands and numeric seek
// positions enter the script. Track metadata stays in the returned data.
struct MusicSnapshot: Sendable {
    enum Result: Sendable { case failed, denied, stopped, track(MusicSnapshot) }
    let title, artist, album: String
    let duration, position: Double
    let playing: Bool
    let date: Date
    var bpm: Double = 0
    var art: Data?
    var key: MusicCovers.Key { .init(title: title, artist: artist, album: album) }

    static let maxArtworkBytes = 10 * 1024 * 1024
    // osascript hex-encodes artwork bytes (2x expansion) plus framing overhead.
    private static let maxBinaryOutputBytes = 24 * 1024 * 1024

    private static func run(_ body: String, binary: Bool = false) -> String? {
        let source = """
        if application id "com.apple.Music" is not running then return ""
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                \(body)
            end tell
        end timeout
        """
        let arguments = (binary ? ["-s", "s"] : []) + ["-e", source]
        let maxBytes = binary ? maxBinaryOutputBytes : 1 * 1024 * 1024
        guard let output = try? ProcessRunner.run(
            "/usr/bin/osascript",
            arguments: arguments,
            timeout: 5,
            maxOutputBytes: maxBytes
        ) else {
            return nil
        }
        if output.exitCode != 0 {
            let error = String(decoding: output.stderr, as: UTF8.self)
            if error.contains("-1743") || error.contains("-1744") { return "automationDenied" }
            return nil
        }
        return String(decoding: output.stdout, as: UTF8.self).trimmingCharacters(in: .newlines)
    }

    static func read(skippingArtwork: Set<MusicCovers.Key>) -> Result {
        guard let result = run("""
            set modeNow to player state
            if modeNow is stopped then return ""
            set trackRef to current track
            set trackArtist to ""
            set trackAlbum to ""
            set trackLength to 0
            set playedTime to 0
            try
                set trackArtist to artist of trackRef
                if trackArtist is missing value then set trackArtist to ""
            end try
            try
                set trackAlbum to album of trackRef
                if trackAlbum is missing value then set trackAlbum to ""
            end try
            try
                set trackLength to duration of trackRef
            end try
            try
                set playedTime to player position
            end try
            set tempo to 0
            try
                set tempo to bpm of trackRef
                if tempo is missing value then set tempo to 0
            end try
            set fields to {name of trackRef, trackArtist, trackAlbum, trackLength, playedTime, (modeNow is playing) as integer, tempo}
            set AppleScript's text item delimiters to (ASCII character 31)
            return fields as text
            """) else { return .failed }
        if result == "automationDenied" { return .denied }
        if result.isEmpty { return .stopped }
        let f = result.components(separatedBy: "\u{1f}")
        guard f.count == 7, !f[0].isEmpty else { return .failed }
        func seconds(_ value: String) -> Double {
            guard let n = Double(value.replacingOccurrences(of: ",", with: ".")), n.isFinite, n >= 0 else { return 0 }
            return n
        }
        var track = MusicSnapshot(title: f[0], artist: f[1], album: f[2],
            duration: seconds(f[3]), position: seconds(f[4]), playing: f[5] == "1", date: Date(), bpm: seconds(f[6]))
        if !skippingArtwork.contains(track.key),
           let raw = run("return raw data of artwork 1 of current track", binary: true),
           raw.hasPrefix("«data "), raw.hasSuffix("»"), raw.count >= 11 {
            // osascript prints a four-character type followed by hex bytes.
            let hex = raw.dropFirst(10).dropLast().utf8
            guard !hex.isEmpty, hex.count % 2 == 0, hex.count / 2 <= Self.maxArtworkBytes else {
                return .track(track)
            }
            var bytes = Data(capacity: hex.count / 2)
            var high: UInt8?
            for char in hex {
                let n: UInt8
                switch char {
                case 48...57: n = char - 48
                case 65...70: n = char - 55
                case 97...102: n = char - 87
                default: return .track(track)
                }
                if let h = high { bytes.append(h << 4 | n); high = nil } else { high = n }
            }
            track.art = bytes
        }
        return .track(track)
    }

    static func send(_ command: String) { _ = run(command) }
}
