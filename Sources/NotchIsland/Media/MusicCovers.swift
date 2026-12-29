import AppKit
import SwiftUI

// Music can send a title-only event, stop/start, and omit the cover on the
// first few polls of a loop. Only decoded images count as cache hits.
struct MusicCovers {
    struct Key: Hashable, Sendable {
        let title: String
        let artist: String
        let album: String
    }

    struct Entry {
        let key: Key
        let image: NSImage
        let accent: Color
    }

    private var recent: [Entry] = []
    private var miss: (key: Key, attempts: Int, retry: Date)?

    func lookup(_ key: Key) -> Entry? {
        if let exact = recent.first(where: { $0.key == key }) { return exact }
        // Distributed notifications may lack the artist or album. Don't
        // guess between different recordings with the same name.
        guard key.artist.isEmpty || key.album.isEmpty else { return nil }
        let matches = recent.filter {
            $0.key.title == key.title && (key.artist.isEmpty || $0.key.artist == key.artist)
                && (key.album.isEmpty || $0.key.album == key.album)
        }
        return matches.count == 1 ? matches.first : nil
    }

    // A sibling track can supply a temporary cover. Never cache it under
    // this title, so a subsequent read can replace it with track-specific art.
    func albumFallback(_ key: Key) -> Entry? {
        guard !key.album.isEmpty, !key.artist.isEmpty else { return nil }
        return recent.first { $0.key.album == key.album && $0.key.artist == key.artist }
    }

    mutating func retryOnReturn(to key: Key) {
        if miss?.key == key { miss = nil }
    }

    func skipReads(at now: Date) -> Set<Key> {
        var keys = Set(recent.map(\.key))
        if let miss, now < miss.retry { keys.insert(miss.key) }
        return keys
    }

    mutating func resolve(_ key: Key, data: Data?, now: Date = Date()) -> Entry? {
        if let data, !data.isEmpty, let image = NSImage(data: data), image.isValid {
            let entry = Entry(key: key, image: image, accent: ArtworkColorExtractor.extractAccent(from: image))
            recent.removeAll { $0.key == key }
            recent.insert(entry, at: 0)
            if recent.count > 12 { recent.removeLast() }
            miss = nil
            return entry
        }
        if let cached = lookup(key) { return cached }
        if miss?.key != key || now >= (miss?.retry ?? .distantPast) {
            let attempts = miss?.key == key ? min(4, (miss?.attempts ?? 0) + 1) : 0
            miss = (key, attempts, now.addingTimeInterval(Double(1 << attempts)))
        }
        return nil
    }
}
