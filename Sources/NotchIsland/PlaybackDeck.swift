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
    var others: [NowPlayingState] {
        let current = front
        return playing.filter { $0 != current }.compactMap { sessions[$0]?.state }
    }

    mutating func select(_ id: String) {
        if sessions[id]?.state.isPlaying == true { selected = id }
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
        if !value.isPlaying && selected == id { selected = nil }
        sessions[id] = Session(state: value, date: date, outputOnly: outputOnly)
    }

    mutating func remove(_ id: String) {
        sessions[id] = nil
        order.removeAll { $0 == id }
        if selected == id { selected = nil }
    }
}
