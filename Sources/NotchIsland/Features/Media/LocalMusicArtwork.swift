import Foundation
import ImageIO
import SQLite3

// Music's URL tracks sometimes expose no artwork through Apple events.
// Match cached metadata to an existing image. Never request the URL.
enum LocalMusicArtwork {
    static func read(title: String, artist: String, album: String) -> Data? {
        guard !title.isEmpty, !artist.isEmpty, !album.isEmpty else { return nil }
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/com.apple.Music")
        let files = root.appendingPathComponent("fsCachedData")
        var handle: OpaquePointer?
        defer { sqlite3_close(handle) }
        guard sqlite3_open_v2(root.appendingPathComponent("Cache.db").path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        let sql = """
        SELECT request_key,isDataOnFS,receiver_data FROM cfurl_cache_response
        JOIN cfurl_cache_receiver_data USING(entry_ID)
        WHERE length(receiver_data) BETWEEN 1 AND 4194304
        ORDER BY entry_ID DESC LIMIT 512
        """
        guard sqlite3_prepare_v2(handle, sql, -1, &query, nil) == SQLITE_OK else { return nil }
        var images = [String: [Data]]()
        var paths = Set<String>()
        var budget = 16 * 1024 * 1024
        while budget > 0 && sqlite3_step(query) == SQLITE_ROW {
            guard let text = sqlite3_column_text(query, 0), let url = URL(string: String(cString: text)),
                  let ptr = sqlite3_column_blob(query, 2) else { continue }
            var data = Data(bytes: ptr, count: Int(sqlite3_column_bytes(query, 2)))
            if sqlite3_column_int(query, 1) != 0 {
                let name = String(decoding: data, as: UTF8.self)
                guard UUID(uuidString: name) != nil else { continue }
                let file = files.appendingPathComponent(name)
                guard let info = try? file.resourceValues(forKeys: [.fileSizeKey,.isRegularFileKey]),
                      info.isRegularFile == true, let size = info.fileSize, size <= min(budget, 4194304),
                      let bytes = try? Data(contentsOf: file, options: .mappedIfSafe) else { continue }
                data = bytes
            }
            budget -= data.count
            if let key = imageKey(url) {
                images[key, default: []].append(data)
            } else if let first = data.first, first == 123 || first == 91,
                      let object = try? JSONSerialization.jsonObject(with: data),
                      let key = match(object, title: title, artist: artist, album: album) {
                paths.insert(key)
            }
        }
        for path in paths {
            for data in (images[path] ?? []).sorted(by: { $0.count > $1.count }) {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { continue }
                return data
            }
        }
        return nil
    }

    private static func imageKey(_ url: URL) -> String? {
        guard url.host?.hasSuffix(".mzstatic.com") == true, url.path.contains("/image/") else { return nil }
        return url.deletingLastPathComponent().path
    }

    static func match(_ object: Any, title: String, artist: String, album: String) -> String? {
        let children: [Any]
        if let item = object as? [String: Any] {
            if item["name"] as? String == title, item["artistName"] as? String == artist,
               item["albumName"] as? String == album, let art = item["artwork"] as? [String: Any],
               let raw = art["url"] as? String, let url = URL(string: raw) { return imageKey(url) }
            children = Array(item.values)
        } else if let list = object as? [Any] { children = list } else { return nil }
        for child in children {
            if let key = match(child, title: title, artist: artist, album: album) { return key }
        }
        return nil
    }
}
