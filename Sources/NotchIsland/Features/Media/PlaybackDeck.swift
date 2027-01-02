import AppKit

// The system remote names one player. Other apps can independently report
// playback, so key snapshots by application rather than by track or window.
struct PlaybackDeck {
    static let music = "com.apple.Music"
    static let spotify = "com.spotify.client"
    static let anonymous = "system.nowPlaying"

    struct Session {
        var state: NowPlayingState
        let date: Date
        var outputOnly = false

        func reading(at now: Date) -> NowPlayingState {
            var copy = state
            if copy.isPlaying {
                let rate = copy.playbackRate > 0 ? copy.playbackRate : 1
                copy.elapsedTime += max(0, now.timeIntervalSince(date)) * rate
                if copy.duration > 0 { copy.elapsedTime = min(copy.elapsedTime, copy.duration) }
            }
            return copy
        }
    }

    private(set) var sessions: [String: Session] = [:]
    private var order: [String] = []
    private var selected: String?

    var playing: [String] { order.filter { sessions[$0]?.state.isPlaying == true } }
    var front: String? {
        let active = playing
        return selected ?? active.first { sessions[$0]?.outputOnly == false } ?? active.first ?? order.first
    }
    private(set) var held: String?
    var cards: [String] { order.filter { sessions[$0]?.state.isPlaying == true || $0 == held } }

    mutating func hold(_ id: String) {
        guard sessions[id] != nil else { return }
        held = id
        selected = playing.first { $0 != id } ?? id
    }

    mutating func cycle(forward: Bool) {
        let ids = cards
        guard ids.count > 1, let front, let index = ids.firstIndex(of: front) else { return }
        select(ids[(index + (forward ? 1 : ids.count - 1)) % ids.count])
    }

    var others: [NowPlayingState] {
        let current = front
        return cards.filter { $0 != current }.compactMap { sessions[$0]?.state }
    }

    /// All active or paused-but-running background media sessions excluding `front`.
    var backgroundSessions: [NowPlayingState] {
        let current = front
        return order.filter { $0 != current }.compactMap { id in
            guard let session = sessions[id], session.state.hasMedia else { return nil }
            return session.state
        }
    }

    mutating func select(_ id: String) {
        if cards.contains(id) { selected = id }
    }

    mutating func selectSession(_ id: String) {
        guard let session = sessions[id] else { return }
        selected = id
        if !session.state.isPlaying {
            held = id
        }
    }

    mutating func update(_ value: NowPlayingState, at date: Date = Date(), outputOnly: Bool = false) {
        let id = value.sourceBundleID
        guard value.hasMedia else { remove(id); return }
        let wasPlaying = sessions[id]?.state.isPlaying == true
        if value.isPlaying && !wasPlaying {
            order.removeAll { $0 == id }
            order.insert(id, at: 0)
        } else if sessions[id] == nil {
            order.append(id)
        }
        if value.isPlaying && !wasPlaying && selected == held && held != id { selected = nil }
        if value.isPlaying && held == id { held = nil }
        if !value.isPlaying && selected == id && held != id { selected = nil }
        sessions[id] = Session(state: value, date: date, outputOnly: outputOnly)
    }

    mutating func remove(_ id: String) {
        if held == id { held = nil }
        sessions[id] = nil
        order.removeAll { $0 == id }
        if selected == id { selected = nil }
    }
}
