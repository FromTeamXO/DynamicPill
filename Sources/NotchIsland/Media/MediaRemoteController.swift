import AppKit
import Combine
import Foundation
import SwiftUI

struct NowPlayingState: Equatable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var artwork: NSImage?
    var sourceBundleID: String = ""
    var sourceAppName: String = ""
    var sourceAppIcon: NSImage?
    var accentColor: Color = ArtworkColorExtractor.defaultAccent
    var duration: TimeInterval = 0
    var elapsedTime: TimeInterval = 0
    var playbackRate: Double = 0
    var isPlaying: Bool = false

    var hasMedia: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var progress: Double {
        guard duration.isFinite, duration > 0, elapsedTime.isFinite else { return 0 }
        return min(max(elapsedTime / duration, 0), 1)
    }

    var remainingTime: TimeInterval {
        max(duration - elapsedTime, 0)
    }

    static func == (lhs: NowPlayingState, rhs: NowPlayingState) -> Bool {
        lhs.title == rhs.title &&
        lhs.artist == rhs.artist &&
        lhs.album == rhs.album &&
        lhs.sourceBundleID == rhs.sourceBundleID &&
        lhs.sourceAppName == rhs.sourceAppName &&
        lhs.duration == rhs.duration &&
        lhs.elapsedTime == rhs.elapsedTime &&
        lhs.playbackRate == rhs.playbackRate &&
        lhs.isPlaying == rhs.isPlaying &&
        lhs.artwork === rhs.artwork &&
        lhs.sourceAppIcon === rhs.sourceAppIcon
    }
}

@MainActor
final class MediaRemoteController: ObservableObject {
    let cover = CoverAnimator()
    @Published private(set) var state = NowPlayingState()
    @Published private(set) var musicAccessDenied = false
    @Published private(set) var trackChangeToken: Int = 0
    @Published private(set) var isCurrentTrackFavorited = false
    @Published private(set) var playbackSpeed: Double = 1.0
    /// Privacy-strict domain hosts only (never full URLs), keyed by browser bundle ID.
    @Published private(set) var activeHosts: [String: String] = [:]
    private static let localFavoritesKey = "media.localFavorites"

    var currentPlatformTheme: MediaPlatformTheme? {
        guard state.hasMedia else { return nil }
        return MediaPlatformTheme.detect(
            bundleID: state.sourceBundleID,
            appName: state.sourceAppName,
            title: state.title,
            artist: state.artist,
            album: state.album,
            host: activeHosts[state.sourceBundleID]
        )
    }

    private typealias RegisterNotificationsFn = @convention(c) (DispatchQueue) -> Void
    private typealias GetNowPlayingInfoFn = @convention(c) (DispatchQueue, @escaping ([String: Any]) -> Void) -> Void
    private typealias GetIsPlayingFn = @convention(c) (DispatchQueue, @escaping (Bool) -> Void) -> Void
    private typealias GetClientFn = @convention(c) (DispatchQueue, @escaping (AnyObject?) -> Void) -> Void
    private typealias ClientStringFn = @convention(c) (AnyObject) -> CFString?
    private typealias SendCommandFn = @convention(c) (UInt32, UnsafeRawPointer?) -> Bool
    private typealias SetElapsedTimeFn = @convention(c) (Double) -> Void

    private let mediaRemoteHandle: UnsafeMutableRawPointer?
    private let registerFn: RegisterNotificationsFn?
    private let getInfoFn: GetNowPlayingInfoFn?
    private let getIsPlayingFn: GetIsPlayingFn?
    private let getClientFn: GetClientFn?
    private let clientBundleFn: ClientStringFn?
    private let clientParentBundleFn: ClientStringFn?
    private let clientDisplayNameFn: ClientStringFn?
    private let sendCommandFn: SendCommandFn?
    private let setElapsedTimeFn: SetElapsedTimeFn?

    private let observeSystem: Bool
    private var deck = PlaybackDeck()
    @Published private(set) var otherPlayers: [NowPlayingState] = []
    private var previousOutputs = Set<String>()
    private var pendingPlayer: String?
    private var waitingForSilence = Set<String>()
    private var outputIDs = Set<String>()
    private var independent = Set<String>()
    private var synthesizedSessionIDs = Set<String>()
    static let maxRemoteArtworkBytes = 10 * 1024 * 1024

    private static func finiteNonNegative(_ value: Double) -> Double {
        value.isFinite && value >= 0 ? value : 0
    }

    private var remoteRevision = 0
    private(set) var remoteArt: Data?
    private(set) var remoteArtID = ""
    private var scrubID: String?
    private var musicCovers = MusicCovers()
    nonisolated(unsafe) private var spotifyToken: NSObjectProtocol?

    private(set) var isScrubbing = false
    private var tickCount = 0
    var panelVisible = false
    private var monitoringEnabled = true
    nonisolated(unsafe) private var tickTimer: Timer?
    private var powerLifecycle: SystemPowerLifecycle?
    nonisolated(unsafe) private var notificationTokens: [NSObjectProtocol] = []

    private enum MRCommand: UInt32 {
        case play = 0
        case pause = 1
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    init(observeSystem: Bool = true) {
        self.observeSystem = observeSystem
        let path = "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote"
        let handle = observeSystem ? dlopen(path, RTLD_NOW) : nil
        self.mediaRemoteHandle = handle

        if let handle {
            registerFn = unsafeBitCast(dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications"), to: RegisterNotificationsFn?.self)
            getInfoFn = unsafeBitCast(dlsym(handle, "MRMediaRemoteGetNowPlayingInfo"), to: GetNowPlayingInfoFn?.self)
            getIsPlayingFn = unsafeBitCast(dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying"), to: GetIsPlayingFn?.self)
            getClientFn = unsafeBitCast(dlsym(handle, "MRMediaRemoteGetNowPlayingClient"), to: GetClientFn?.self)
            clientBundleFn = unsafeBitCast(dlsym(handle, "MRNowPlayingClientGetBundleIdentifier"), to: ClientStringFn?.self)
            clientParentBundleFn = unsafeBitCast(dlsym(handle, "MRNowPlayingClientGetParentAppBundleIdentifier"), to: ClientStringFn?.self)
            clientDisplayNameFn = unsafeBitCast(dlsym(handle, "MRNowPlayingClientGetDisplayName"), to: ClientStringFn?.self)
            sendCommandFn = unsafeBitCast(dlsym(handle, "MRMediaRemoteSendCommand"), to: SendCommandFn?.self)
            setElapsedTimeFn = unsafeBitCast(dlsym(handle, "MRMediaRemoteSetElapsedTime"), to: SetElapsedTimeFn?.self)
        } else {
            registerFn = nil
            getInfoFn = nil
            getIsPlayingFn = nil
            getClientFn = nil
            clientBundleFn = nil
            clientParentBundleFn = nil
            clientDisplayNameFn = nil
            sendCommandFn = nil
            setElapsedTimeFn = nil
        }

        guard observeSystem else { return }
        let musicToken = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] notification in
            let fields = notification.userInfo
            let title = fields?["Name"] as? String ?? ""
            let artist = fields?["Artist"] as? String ?? ""
            let status = fields?["Player State"] as? String
            let duration = (fields?["Total Time"] as? Double ?? 0) / 1000
            Task { @MainActor [weak self] in
                guard let self else { return }
                receiveMusicEvent(status: status, title: title, artist: artist, duration: duration)
                pollMusic()
            }
        }
        self.musicToken = musicToken
        spotifyToken = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] note in
            let fields = note.userInfo
            let status = fields?["Player State"] as? String
            let title = fields?["Name"] as? String ?? ""
            let artist = fields?["Artist"] as? String ?? ""
            let duration = (fields?["Duration"] as? Double ?? 0) / 1000
            Task { @MainActor [weak self] in
                self?.playerEvent(id: PlaybackDeck.spotify, name: "Spotify", status: status,
                                  title: title, artist: artist, duration: duration)
            }
        }
        setupNotifications()
        refreshNowPlaying()
        startTimer()
        powerLifecycle = SystemPowerLifecycle { [weak self] suspended in
            guard let self else { return }
            if suspended {
                stopTimer()
            } else if monitoringEnabled {
                updateLiveElapsed()
                refreshOutputs()
                refreshNowPlaying()
                startTimer()
            }
        }
    }

    func setMonitoringEnabled(_ enabled: Bool) {
        guard enabled != monitoringEnabled else { return }
        monitoringEnabled = enabled
        if enabled {
            guard observeSystem, powerLifecycle?.isSuspended != true else { return }
            updateLiveElapsed()
            refreshOutputs()
            refreshNowPlaying()
            startTimer()
        } else {
            stopTimer()
        }
    }

    nonisolated(unsafe) private var musicToken: NSObjectProtocol?

    deinit {
        if let musicToken { DistributedNotificationCenter.default().removeObserver(musicToken) }
        if let spotifyToken { DistributedNotificationCenter.default().removeObserver(spotifyToken) }
        tickTimer?.invalidate()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func receiveMusicEvent(status: String?, title: String, artist: String, duration: Double) {
        musicRevision &+= 1
        playerEvent(id: PlaybackDeck.music, name: "Music", status: status, title: title, artist: artist, duration: duration)
    }

    func playerEvent(id: String, name: String, status: String?, title: String, artist: String, duration: Double) {
        if id == PlaybackDeck.spotify {
            spotifyRevision &+= 1
            if status != "Stopped" { deferSpotifyRefresh() }
        }
        let now = Date()
        switch status {
        case "Stopped":
            if id == PlaybackDeck.spotify { lastSpotifyKey = nil }
            if id == PlaybackDeck.music { lastMusicKey = nil }
            independent.remove(id)
            deck.remove(id)
        case "Playing", "Paused":
            let playing = status == "Playing"
            var value = deck.sessions[id]?.reading(at: now)
            if !title.isEmpty && (value?.title != title || (!artist.isEmpty && value?.artist != artist)) {
                let cover = id == PlaybackDeck.music
                    ? musicCovers.lookup(.init(title: title, artist: artist, album: "")) : nil
                value = NowPlayingState(title: title, artist: artist, artwork: cover?.image, sourceBundleID: id,
                    sourceAppName: name, sourceAppIcon: appIcon(id),
                    accentColor: cover?.accent ?? ArtworkColorExtractor.defaultAccent,
                    duration: Self.finiteNonNegative(duration))
            }
            guard var value else { return }
            value.isPlaying = playing
            value.playbackRate = playing ? 1 : 0
            independent.insert(id)
            deck.update(value, at: now)
        default: return
        }
        publish(at: now)
    }

    private func appIcon(_ id: String) -> NSImage? {
        deck.sessions[id]?.state.sourceAppIcon ?? NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.icon
    }

    func cyclePlayer(forward: Bool) {
        guard !isScrubbing else { return }
        deck.cycle(forward: forward)
        publish()
    }

    func selectPlayer(_ id: String) {
        guard !isScrubbing else { return }
        deck.select(id)
        publish()
    }

    private func publish(at now: Date = Date()) {
        // The same song can arrive anonymously before its app notification.
        if remoteBundleID == PlaybackDeck.anonymous, let system = deck.sessions[remoteBundleID] {
            let matches = independent.filter { id in
                guard let player = deck.sessions[id]?.state else { return false }
                return player.title == system.state.title && !player.artist.isEmpty && player.artist == system.state.artist
            }
            if matches.count == 1, let match = matches.first {
                deck.remove(remoteBundleID)
                remoteBundleID = match
            }
        }
        let others = deck.others
        if otherPlayers != others { otherPlayers = others }
        var next = deck.front.flatMap { deck.sessions[$0]?.reading(at: now) } ?? NowPlayingState()
        if deck.sessions.isEmpty || (!next.isPlaying && !remoteArtID.isEmpty && remoteArtID == next.sourceBundleID) {
            remoteArt = nil
            remoteArtID = ""
        }
        if isScrubbing && scrubID != next.sourceBundleID { cancelScrubbing() }
        if isScrubbing && scrubID == next.sourceBundleID { next.elapsedTime = state.elapsedTime }
        if next.isPlaying && (!state.isPlaying || state.title != next.title ||
            state.artist != next.artist || state.sourceBundleID != next.sourceBundleID) {
            trackChangeToken += 1
        }
        if state.title != next.title || state.sourceBundleID != next.sourceBundleID {
            playbackSpeed = 1.0
            if next.sourceBundleID == PlaybackDeck.music {
                isCurrentTrackFavorited = false
            } else {
                isCurrentTrackFavorited = isLocalFavorite(bundleID: next.sourceBundleID, title: next.title, artist: next.artist)
            }
        }
        if state.sourceBundleID != next.sourceBundleID { toggleHint = nil }
        if state != next { state = next }
    }

    var canControl: Bool {
        if !state.hasMedia { return true }
        if musicActive && UserDefaults.standard.bool(forKey: "allowMusicAutomation") && !musicAccessDenied { return true }
        return remoteBundleID == state.sourceBundleID && !remoteTitle.isEmpty
    }

    var canTransport: Bool { canControl || PlayerCommand.hasTransport(state.sourceBundleID) }
    var idle: Bool { !state.isPlaying && !otherPlayers.contains(where: { $0.isPlaying }) }

    private var readingTiming = Set<String>()
    private var lastProbe: [String: Date] = [:]

    private func probe(_ id: String, app: NSRunningApplication) {
        let isBrowserApp = PlayerCommand.isBrowser(id)
        guard isBrowserApp || PlayerCommand.hasTransport(id),
              !readingTiming.contains(id), pendingPlayer != id,
              Date().timeIntervalSince(lastProbe[id] ?? .distantPast) >= (panelVisible ? 1.4 : 2.2) else { return }
        let started = Date()
        lastProbe[id] = started
        readingTiming.insert(id)
        let title = deck.sessions[id]?.state.title
        let appName = app.localizedName ?? id
        Task {
            let (timing, tabInfo) = await Task.detached(priority: .utility) { () -> (PlayerCommand.Timing?, (host: String?, title: String?)) in
                let t = PlayerCommand.hasTransport(id) ? PlayerCommand.timing(id) : nil
                let info = isBrowserApp ? PlayerCommand.activeTabHostAndTitle(for: id) : (nil, nil)
                return (t, info)
            }.value
            readingTiming.remove(id)
            guard lastProbe[id] == started, !app.isTerminated, previousOutputs.contains(id),
                  pendingPlayer != id, deck.sessions[id]?.state.title == title,
                  powerLifecycle?.isSuspended != true, scrubID != id else { return }

            if isBrowserApp {
                if let host = tabInfo.host, !host.isEmpty {
                    activeHosts[id] = host
                } else {
                    activeHosts.removeValue(forKey: id)
                }
            }

            let resolvedTheme = isBrowserApp
                ? MediaPlatformTheme.detect(
                    bundleID: id,
                    appName: appName,
                    title: tabInfo.title ?? title ?? "",
                    artist: "",
                    album: "",
                    host: activeHosts[id]
                )
                : nil

            guard let timing else {
                // Keep actively-outputting browser sessions alive using active tab host + title
                // even for Firefox/Zen/Orion or when JS from Apple Events is disabled.
                if isBrowserApp, previousOutputs.contains(id) {
                    let existing = deck.sessions[id]?.state
                    let isOutputOnly = existing == nil ? true : (deck.sessions[id]?.outputOnly ?? true)
                    let resolvedTitle = (tabInfo.title?.isEmpty == false ? tabInfo.title : nil) ?? existing?.title ?? appName
                    let icon = existing?.sourceAppIcon ?? appIcon(id)
                    var sessionState = existing ?? NowPlayingState(
                        title: resolvedTitle,
                        artist: resolvedTheme?.displayName ?? "Audio output",
                        sourceBundleID: id,
                        sourceAppName: appName,
                        sourceAppIcon: icon,
                        accentColor: resolvedTheme?.primaryColor ?? ArtworkColorExtractor.extractAccent(from: icon)
                    )
                    if let tabTitle = tabInfo.title, !tabTitle.isEmpty {
                        sessionState.title = tabTitle
                    }
                    if isOutputOnly, let resolvedTheme {
                        sessionState.artist = resolvedTheme.displayName
                        sessionState.accentColor = resolvedTheme.primaryColor
                    }
                    sessionState.isPlaying = true
                    sessionState.playbackRate = 1
                    deck.update(sessionState, outputOnly: isOutputOnly)
                    publish()
                }
                return
            }
            applyTiming(timing, id: id, name: appName)
            if isBrowserApp, var updated = deck.sessions[id]?.state {
                let isOutputOnly = deck.sessions[id]?.outputOnly ?? true
                if let tabTitle = tabInfo.title, !tabTitle.isEmpty {
                    updated.title = tabTitle
                }
                if isOutputOnly, let resolvedTheme {
                    updated.artist = resolvedTheme.displayName
                    updated.accentColor = resolvedTheme.primaryColor
                }
                deck.update(updated, outputOnly: isOutputOnly)
                publish()
            }
        }
    }

    func applyTiming(_ timing: PlayerCommand.Timing, id: String, name: String) {
        let session = deck.sessions[id]
        if !timing.playing {
            let isBrowserApp = PlayerCommand.isBrowser(id)
            let isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
            if !isBrowserApp && isRunning {
                // Keep dedicated music app cards visible while paused in the background.
                if var paused = session?.state {
                    paused.isPlaying = false
                    paused.playbackRate = 0
                    paused.elapsedTime = timing.position
                    if timing.duration > 0 { paused.duration = timing.duration }
                    deck.update(paused, outputOnly: session?.outputOnly ?? false)
                    publish()
                }
                return
            }
            if session?.outputOnly == true && deck.held != id {
                deck.remove(id)
                activeHosts.removeValue(forKey: id)
                publish()
            }
            return
        }
        if PlayerCommand.isBrowser(id) { waitingForSilence.remove(id) }
        guard !waitingForSilence.contains(id) else { return }
        var player = session?.state ?? NowPlayingState(title: name, artist: "Audio output",
            sourceBundleID: id, sourceAppName: name, sourceAppIcon: appIcon(id))
        player.isPlaying = true
        player.playbackRate = 1
        player.elapsedTime = timing.position
        if timing.duration > 0 { player.duration = timing.duration }
        deck.update(player, outputOnly: session?.outputOnly ?? true)
        publish()
    }

    private func refreshOutputs() {
        let apps = MicrophoneActivity.playbackApps()
        let active = Set(apps?.keys.map { $0 } ?? [])
        let sustained = active.intersection(previousOutputs)
        outputIDs = active.union(previousOutputs)
        previousOutputs = active
        if apps != nil {
            waitingForSilence.formIntersection(active)
            if let id = deck.held, !PlayerCommand.isBrowser(id), !waitingForSilence.contains(id), sustained.contains(id),
               let session = deck.sessions[id], session.outputOnly {
                var resumed = session.state
                resumed.isPlaying = true
                resumed.playbackRate = 1
                deck.update(resumed, outputOnly: true)
            }
        }
        for id in Array(deck.sessions.keys) where id != PlaybackDeck.anonymous {
            let exited = NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
            let isBrowserApp = PlayerCommand.isBrowser(id)
            if exited {
                deck.remove(id)
                independent.remove(id)
                activeHosts.removeValue(forKey: id)
            } else if isBrowserApp && pendingPlayer != id && deck.held != id && !independent.contains(id) && id != remoteBundleID && !outputIDs.contains(id) {
                deck.remove(id)
                independent.remove(id)
                activeHosts.removeValue(forKey: id)
            }
        }
        for id in sustained.sorted() {
            guard remoteBundleID != PlaybackDeck.anonymous else { continue }
            guard let app = apps?[id], let name = app.localizedName else { continue }
            // A browser can hold Core Audio open indefinitely after playback stops.
            // Require a real Now Playing session or a verified playing element.
            if PlayerCommand.isBrowser(id) {
                if remoteBundleID != id || deck.sessions[id]?.outputOnly == true {
                    probe(id, app: app)
                }
                continue
            }
            if panelVisible && id != PlaybackDeck.spotify { probe(id, app: app) }
            guard deck.sessions[id] == nil else { continue }
            let icon = app.icon
            deck.update(NowPlayingState(title: name, artist: "Audio output", sourceBundleID: id,
                sourceAppName: name, sourceAppIcon: icon, accentColor: ArtworkColorExtractor.extractAccent(from: icon),
                playbackRate: 1, isPlaying: true), outputOnly: true)
        }
        publish()
    }

    private func setupNotifications() {
        registerFn?(DispatchQueue.main)

        let center = NotificationCenter.default
        let names = [
            "kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            "kMRMediaRemoteNowPlayingApplicationDidChangeNotification"
        ]

        for rawName in names {
            let token = center.addObserver(
                forName: Notification.Name(rawName),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshNowPlaying()
                }
            }
            notificationTokens.append(token)
        }
    }

    private func startTimer() {
        guard tickTimer == nil else { return }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.tickCount += 1
                // The closed pill interpolates beats locally. Publish elapsed
                // time at full resolution only for visible playback controls.
                if self.panelVisible || self.tickCount % 10 == 0 { self.updateLiveElapsed() }
                if self.tickCount % 8 == 0 { self.refreshOutputs() }
                // Track changes still trigger immediate notifications. Back off
                // the AppleScript watchdog when the panel is closed.
                let watchdog = self.panelVisible || self.musicFailures > 0 ? 15 : 30
                if self.tickCount % watchdog == 0 {
                    self.refreshNowPlaying()
                }
            }
        }
    }

    private func stopTimer() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    private let musicQueue = DispatchQueue(label: "NotchIsland.Music", qos: .userInitiated)
    private var pollingMusic = false
    private(set) var tempo = 0.0
    var musicActive: Bool { state.sourceBundleID == PlaybackDeck.music }
    private var remotePlaying = false
    private var remoteTitle = ""
    private var remoteBundleID = ""
    private var remoteAppName = ""
    private var musicFailures = 0
    private var musicRevision = 0
    private var retryAfter = Date.distantPast

    @Published private(set) var safariStatus: OSStatus?
    @Published private(set) var requestingSafari = false

    func requestSafariAccess() {
        guard !requestingSafari else { return }
        requestingSafari = true
        Task {
            let status = await Task.detached { PlayerCommand.permission(for: "com.apple.Safari") }.value
            safariStatus = status
            requestingSafari = false
            if CommandLine.arguments.contains("--request-safari") {
                FileHandle.standardOutput.write(Data("Safari Automation result \(status)\n".utf8))
            }
        }
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    func openMusicApp() {
        openPlayer(state.hasMedia ? state.sourceBundleID : PlaybackDeck.music)
    }

    var connectablePlayers: [String] {
        (PlayerCommand.webPlayers.union([PlaybackDeck.spotify, "org.videolan.vlc"]))
            .filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }.sorted()
    }

    func playerName(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.deletingPathExtension().lastPathComponent ?? id
    }

    func connect(_ id: String) {
        guard PlayerCommand.hasTransport(id) else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
            toggleHint = "Open " + playerName(id) + " first, then connect again."
            return
        }
        Task {
            let status = await Task.detached { PlayerCommand.permission(for: id) }.value
            if id == "com.apple.Safari" { safariStatus = status }
            lastProbe[id] = nil
            toggleHint = status == 0 ? nil : "Check Automation access for " + playerName(id) + "."
            if id == PlaybackDeck.spotify { pollSpotify() }
            refreshOutputs()
        }
    }

    func openPlayer(_ id: String) {
        guard id != PlaybackDeck.anonymous, !id.isEmpty else { return }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            running.activate()
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else if id == PlaybackDeck.spotify, let url = URL(string: "https://open.spotify.com/") {
            NSWorkspace.shared.open(url)
        }
    }

    func automationChanged(enabled: Bool) {
        if !enabled {
            musicRevision &+= 1
            musicAccessDenied = false
            releaseMusic()
        }
        retryMusic()
    }

    func retryMusic() {
        retryAfter = .distantPast
        refreshNowPlaying()
    }

    private var spotifyRevision = 0
    private var readingSpotify = false
    private var spotifyCovers = MusicCovers()
    private var coverTask: Task<Void, Never>?
    private var requestedCover: URL?
    private var spotifySample: SpotifySnapshot?
    private var lastMusicKey: MusicCovers.Key?
    private var lastSpotifyKey: MusicCovers.Key?

    private func deferSpotifyRefresh() {
        guard observeSystem else { return }
        Task { [weak self] in self?.pollSpotify() }
    }

    private func pollSpotify() {
        guard observeSystem, !readingSpotify, pendingPlayer != PlaybackDeck.spotify,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: PlaybackDeck.spotify).first else { return }
        readingSpotify = true
        let revision = spotifyRevision
        Task {
            let sample = await Task.detached(priority: .utility) { SpotifySnapshot.read() }.value
            readingSpotify = false
            guard !app.isTerminated, powerLifecycle?.isSuspended != true else { return }
            guard revision == spotifyRevision else { pollSpotify(); return }
            if let sample, pendingPlayer != PlaybackDeck.spotify, scrubID != PlaybackDeck.spotify {
                receiveSpotify(sample)
            }
        }
    }

    func receiveSpotify(_ sample: SpotifySnapshot) {
        let id = PlaybackDeck.spotify
        let old = deck.sessions[id]?.state
        guard sample.playing || old != nil else { return }
        let key = MusicCovers.Key(title: sample.title, artist: sample.artist, album: sample.album)
        let same = old?.title == sample.title && old?.artist == sample.artist &&
            (old?.album.isEmpty == true || old?.album == sample.album)
        if lastSpotifyKey != key {
            spotifyCovers.retryOnReturn(to: key)
            lastSpotifyKey = key
        }
        let cached = spotifyCovers.lookup(key)
        let fallback = musicCovers.lookup(key) ?? spotifyCovers.albumFallback(key) ?? musicCovers.albumFallback(key)
        let image = cached?.image ?? (same ? old?.artwork : nil) ?? fallback?.image
        let player = NowPlayingState(title: sample.title, artist: sample.artist, album: sample.album,
            artwork: image, sourceBundleID: id, sourceAppName: "Spotify", sourceAppIcon: appIcon(id),
            accentColor: cached?.accent ?? (same ? old?.accentColor : nil) ?? ArtworkColorExtractor.defaultAccent,
            duration: sample.duration, elapsedTime: sample.position, playbackRate: sample.playing ? 1 : 0,
            isPlaying: sample.playing)
        spotifySample = sample
        independent.insert(id)
        deck.update(player, at: sample.date)
        publish()
        if requestedCover != sample.cover || !same {
            coverTask?.cancel()
            requestedCover = nil
        }
        guard observeSystem, cached == nil, let url = sample.cover, requestedCover == nil,
              !spotifyCovers.skipReads(at: Date()).contains(key) else { return }
        requestedCover = url
        coverTask = Task { [weak self] in
            let data = try? await SpotifySnapshot.image(url)
            guard !Task.isCancelled, let self else { return }
            requestedCover = nil
            applySpotifyArtwork(data, key: key)
        }
    }

    func applySpotifyArtwork(_ data: Data?, key: MusicCovers.Key) {
        guard let entry = spotifyCovers.resolve(key, data: data),
              var player = deck.sessions[PlaybackDeck.spotify]?.reading(at: Date()),
              player.title == key.title, player.artist == key.artist, player.album == key.album else { return }
        player.artwork = entry.image
        player.accentColor = entry.accent
        deck.update(player)
        publish()
    }

    func refreshNowPlaying() {
        pollSpotify()
        pollMusic()
        remoteRevision &+= 1
        let revision = remoteRevision
        let bundleFn = clientBundleFn
        let parentFn = clientParentBundleFn
        let nameFn = clientDisplayNameFn
        let isPlayingFn = getIsPlayingFn
        let infoFn = getInfoFn

        if let getClientFn {
            getClientFn(DispatchQueue.main) { [weak self] client in
                var bundleID = ""
                var appName = ""
                if let client {
                    let parent = parentFn?(client) as String?
                    let leaf = bundleFn?(client) as String?
                    bundleID = (parent?.isEmpty == false ? parent : leaf) ?? ""
                    appName = (nameFn?(client) as String?) ?? ""
                }
                let deliver: (Bool, [String: Any]) -> Void = { [weak self] playing, info in
                    Task { @MainActor [weak self] in
                        guard self?.remoteRevision == revision else { return }
                        self?.handleMediaRemoteUpdate(bundleID: bundleID, appName: appName, playing: playing, info: info)
                    }
                }
                if let isPlayingFn {
                    isPlayingFn(DispatchQueue.main) { playing in
                        if let infoFn {
                            infoFn(DispatchQueue.main) { info in deliver(playing, info) }
                        } else {
                            deliver(playing, [:])
                        }
                    }
                } else if let infoFn {
                    infoFn(DispatchQueue.main) { info in deliver(false, info) }
                } else {
                    deliver(false, [:])
                }
            }
        } else {
            infoFn?(DispatchQueue.main) { [weak self] info in
                Task { @MainActor [weak self] in
                    guard self?.remoteRevision == revision else { return }
                    self?.handleMediaRemoteUpdate(bundleID: "", appName: "", playing: false, info: info)
                }
            }
        }
    }

    func handleMediaRemoteUpdate(bundleID: String, appName: String, playing: Bool, info: [String: Any]) {
        let rawTitle = (info["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rate = Self.finiteNonNegative((info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double) ?? 0)
        let duration = Self.finiteNonNegative((info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double) ?? 0)
        let music = info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? Bool == true
        var id = bundleID
        if id.isEmpty && !rawTitle.isEmpty {
            let matching = independent.filter { deck.sessions[$0]?.state.title == rawTitle }
            if music { id = PlaybackDeck.music }
            else if matching.count == 1, let match = matching.first { id = match }
            else { id = PlaybackDeck.anonymous }
        }
        let isBrowserApp = PlayerCommand.isBrowser(id)
        let isWhatsApp = MediaPlatformTheme.isWhatsAppBundle(id)
            || (activeHosts[id]?.lowercased().contains("whatsapp") == true)
        let isActive = (isBrowserApp || isWhatsApp) ? playing : (rate > 0 || playing)
        // Short looping clips (e.g. WhatsApp statuses on Desktop or Web) often emit
        // active MediaRemote updates with an empty title. Synthesize a clean app label
        // instead of dropping the session so the waveform and controls keep working,
        // and track synthesized IDs so they tear down immediately once silent/paused.
        let fallbackTitle: String?
        if rawTitle.isEmpty && isActive && !id.isEmpty && id != PlaybackDeck.anonymous {
            if isWhatsApp {
                fallbackTitle = "WhatsApp"
            } else if isBrowserApp || duration > 0 {
                let resolvedName = appName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !resolvedName.isEmpty {
                    fallbackTitle = resolvedName
                } else {
                    fallbackTitle = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                        .first?.localizedName
                }
            } else {
                fallbackTitle = nil
            }
        } else {
            fallbackTitle = nil
        }

        if !rawTitle.isEmpty {
            synthesizedSessionIDs.remove(id)
        } else if fallbackTitle != nil {
            synthesizedSessionIDs.insert(id)
        }

        let shouldDropSynthesized = !isActive && (synthesizedSessionIDs.contains(id) || (rawTitle.isEmpty && isWhatsApp))
        if shouldDropSynthesized {
            synthesizedSessionIDs.remove(id)
            deck.remove(id)
        }

        let title = (rawTitle.isEmpty && !shouldDropSynthesized) ? (fallbackTitle ?? "") : (shouldDropSynthesized ? "" : rawTitle)
        let prior = remoteBundleID
        remoteBundleID = title.isEmpty ? "" : id
        remoteAppName = appName
        remotePlaying = playing
        remoteTitle = title
        if !prior.isEmpty && prior != remoteBundleID && prior != deck.held && !independent.contains(prior) && (PlayerCommand.isBrowser(prior) || synthesizedSessionIDs.contains(prior) || MediaPlatformTheme.isWhatsAppBundle(prior) || !outputIDs.contains(prior)) {
            synthesizedSessionIDs.remove(prior)
            deck.remove(prior)
        }
        if !title.isEmpty { apply(info: info, fallbackTitle: fallbackTitle) }
        if prior != remoteBundleID || shouldDropSynthesized { objectWillChange.send() }
        publish()
    }

    /// Tears down any title-synthesized media session (e.g. untitled WhatsApp status clips)
    /// when global CoreAudio output becomes silent so waveforms never get stuck ON.
    func clearSynthesizedIfSilent() {
        guard !synthesizedSessionIDs.isEmpty else { return }
        let staleIDs = synthesizedSessionIDs
        synthesizedSessionIDs.removeAll()
        for id in staleIDs {
            deck.remove(id)
            if remoteBundleID == id {
                remoteBundleID = ""
                remoteTitle = ""
                remotePlaying = false
            }
        }
        objectWillChange.send()
        publish()
    }

    private func pollMusic() {
        guard UserDefaults.standard.bool(forKey: "allowMusicAutomation"), !pollingMusic else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            releaseMusic()
            return
        }
        guard Date() >= retryAfter else { return }
        pollingMusic = true
        let revision = musicRevision
        let cached = musicCovers.skipReads(at: Date())
        musicQueue.async { [weak self] in
            let result = MusicSnapshot.read(skippingArtwork: cached)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                pollingMusic = false
                guard revision == musicRevision else {
                    pollMusic()
                    return
                }
                receiveMusicSnapshot(result)
            }
        }
    }

    func receiveMusicSnapshot(_ result: MusicSnapshot.Result) {
        switch result {
        case .denied:
            musicAccessDenied = true
            retryAfter = Date().addingTimeInterval(15)
            if !independent.contains(PlaybackDeck.music) { releaseMusic() }
        case .failed:
            musicFailures += 1
            if musicFailures >= 3 && !independent.contains(PlaybackDeck.music) { releaseMusic() }
        case .stopped:
            musicAccessDenied = false
            releaseMusic()
        case .track(let track):
            tempo = track.bpm
            if musicAccessDenied { musicAccessDenied = false }
            musicFailures = 0
            if lastMusicKey != track.key {
                musicCovers.retryOnReturn(to: track.key)
                lastMusicKey = track.key
            }
            let cover = musicCovers.resolve(track.key, data: track.art)
                ?? spotifyCovers.lookup(track.key) ?? musicCovers.albumFallback(track.key) ?? spotifyCovers.albumFallback(track.key)
            let id = PlaybackDeck.music
            independent.insert(id)
            deck.update(NowPlayingState(title: track.title, artist: track.artist, album: track.album,
                artwork: cover?.image, sourceBundleID: id, sourceAppName: "Music",
                sourceAppIcon: appIcon(id), accentColor: cover?.accent ?? ArtworkColorExtractor.defaultAccent,
                duration: Self.finiteNonNegative(track.duration),
                elapsedTime: Self.finiteNonNegative(track.position), playbackRate: track.playing ? 1 : 0, isPlaying: track.playing), at: track.date)
            publish()
        }
    }

    func receiveExternalMedia(title: String, artist: String = "", bundleID: String, appName: String,
                              appIcon: NSImage? = nil, duration: TimeInterval = 0, playing: Bool = true) {
        remoteBundleID = bundleID
        remoteTitle = title
        deck.update(NowPlayingState(title: title, artist: artist, sourceBundleID: bundleID,
            sourceAppName: appName, sourceAppIcon: appIcon, accentColor: ArtworkColorExtractor.extractAccent(from: appIcon),
            duration: Self.finiteNonNegative(duration), playbackRate: playing ? 1 : 0, isPlaying: playing))
        publish()
    }

    private func releaseMusic() {
        independent.remove(PlaybackDeck.music)
        deck.remove(PlaybackDeck.music)
        publish()
    }

    private func sendMusic(_ command: String) -> Bool {
        guard UserDefaults.standard.bool(forKey: "allowMusicAutomation"), musicActive, !musicAccessDenied else { return false }
        musicRevision &+= 1
        musicQueue.async { [weak self] in
            MusicSnapshot.send(command)
            DispatchQueue.main.async { [weak self] in self?.pollMusic() }
        }
        return true
    }

    private func apply(info: [String: Any], fallbackTitle: String? = nil) {
        let rawTitle = ((info["kMRMediaRemoteNowPlayingInfoTitle"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? (fallbackTitle ?? "") : rawTitle
        let rawArtist = (info["kMRMediaRemoteNowPlayingInfoArtist"] as? String) ?? ""
        let artist: String
        if rawArtist.isEmpty, fallbackTitle != nil {
            if MediaPlatformTheme.isWhatsAppBundle(remoteBundleID)
                || (activeHosts[remoteBundleID]?.lowercased().contains("whatsapp") == true) {
                artist = "Status"
            } else {
                artist = "Media playing"
            }
        } else {
            artist = rawArtist
        }
        let album = (info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String) ?? ""
        let duration = Self.finiteNonNegative((info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double) ?? 0)
        let elapsed = Self.finiteNonNegative((info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double) ?? 0)
        let rate = Self.finiteNonNegative((info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double) ?? 0)
        let timestamp = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date
        let id = remoteBundleID
        let prior = deck.sessions[id]?.state
        let icon = appIcon(id)
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first
        let name = remoteAppName.isEmpty ? (app?.localizedName ?? prior?.sourceAppName ?? "Now Playing") : remoteAppName
        let same = prior?.title == title && (artist.isEmpty || prior?.artist.isEmpty == true || prior?.artist == artist)
            && (album.isEmpty || prior?.album.isEmpty == true || prior?.album == album)
        let browser = PlayerCommand.isBrowser(id)
        let isWhatsApp = MediaPlatformTheme.isWhatsAppBundle(id)
            || (activeHosts[id]?.lowercased().contains("whatsapp") == true)
        let active = (browser || isWhatsApp) ? remotePlaying : (rate > 0 || remotePlaying)
        if (browser || isWhatsApp) && !active && (!same || synthesizedSessionIDs.contains(id)) {
            synthesizedSessionIDs.remove(id)
            deck.remove(id)
            return
        }
        // Reject delayed snapshots before storing any artwork.
        if independent.contains(id), let prior {
            guard same, prior.isPlaying == active else { return }
        }
        let data = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
        var art = same ? prior?.artwork : nil
        let key = MusicCovers.Key(title: title,
            artist: same && artist.isEmpty ? prior?.artist ?? "" : artist,
            album: same && album.isEmpty ? prior?.album ?? "" : album)
        if let data, remoteArtID != id || data != remoteArt || art == nil {
            if id == PlaybackDeck.music {
                art = musicCovers.resolve(key, data: data)?.image ?? art
                remoteArt = data
                remoteArtID = id
            } else if id == PlaybackDeck.spotify, data.count <= Self.maxRemoteArtworkBytes,
                      let entry = spotifyCovers.resolve(key, data: data) {
                art = entry.image
                remoteArt = data
                remoteArtID = id
            } else if data.count <= Self.maxRemoteArtworkBytes,
                      let decoded = NSImage(data: data), decoded.isValid {
                art = decoded
                remoteArt = data
                remoteArtID = id
            } else if !same || remoteArtID != id {
                remoteArt = nil
                remoteArtID = ""
            }
        }
        if id == PlaybackDeck.spotify, same, let sample = spotifySample,
           sample.title == title, sample.artist == prior?.artist, Date().timeIntervalSince(sample.date) < 4 {
            // Keep the independent player clock when macOS repeats an older position.
            if prior?.artwork == nil, let art, var current = deck.sessions[id]?.reading(at: Date()) {
                current.artwork = art
                current.accentColor = ArtworkColorExtractor.extractAccent(from: art)
                deck.update(current)
            }
            return
        }
        if id == PlaybackDeck.music {
            art = art ?? musicCovers.lookup(key)?.image
            if independent.contains(id), UserDefaults.standard.bool(forKey: "allowMusicAutomation"),
               !musicAccessDenied {
                // A system cover can fill a missing AppleScript image, but
                // must not rewind Music's independent playback clock.
                if prior?.artwork !== art, let art, var current = deck.sessions[id]?.reading(at: Date()) {
                    current.artwork = art
                    current.accentColor = ArtworkColorExtractor.extractAccent(from: art)
                    deck.update(current)
                }
                return
            }
        }
        let current = deck.sessions[id]?.reading(at: Date())
        let position = Self.finiteNonNegative(info["kMRMediaRemoteNowPlayingInfoElapsedTime"] == nil && same ? current?.elapsedTime ?? 0 : elapsed)
        deck.update(NowPlayingState(title: title, artist: artist, album: album,
            artwork: art, sourceBundleID: id, sourceAppName: name, sourceAppIcon: icon,
            accentColor: ArtworkColorExtractor.extractAccent(from: art ?? icon),
            duration: duration, elapsedTime: position, playbackRate: rate, isPlaying: active),
            at: info["kMRMediaRemoteNowPlayingInfoElapsedTime"] == nil ? Date() : timestamp ?? Date())
    }

    func updateLiveElapsed() {
        guard state.isPlaying, !isScrubbing, let session = deck.sessions[state.sourceBundleID] else { return }
        state.elapsedTime = session.reading(at: Date()).elapsedTime
    }

    var switcherPlayers: [NowPlayingState] {
        deck.backgroundSessions
    }

    func selectPlayerSession(_ id: String) {
        deck.selectSession(id)
        publish()
    }

    var activeTabLabel: String {
        guard state.hasMedia else { return "Media" }
        switch state.sourceBundleID {
        case PlaybackDeck.music: return "Apple Music"
        case PlaybackDeck.spotify: return "Spotify"
        case "org.videolan.vlc": return "VLC"
        case "com.apple.podcasts": return "Podcasts"
        case "com.google.Chrome": return "Chrome"
        case "com.apple.Safari": return "Safari"
        case "com.microsoft.edgemac": return "Edge"
        case "com.brave.Browser": return "Brave"
        case "company.thebrowser.Browser": return "Arc"
        case "org.mozilla.firefox": return "Firefox"
        case "com.operasoftware.Opera": return "Opera"
        case "com.vivaldi.Vivaldi": return "Vivaldi"
        case "app.zen-browser.zen": return "Zen"
        case "com.kagi.kagimacOS": return "Orion"
        case "org.chromium.Chromium": return "Chromium"
        default:
            return state.sourceAppName.isEmpty ? "Media" : state.sourceAppName
        }
    }

    private var toggleHintClearTask: Task<Void, Never>?

    @Published private(set) var sendingToggle = false
    @Published private(set) var toggleHint: String? {
        didSet {
            toggleHintClearTask?.cancel()
            toggleHintClearTask = nil
            guard let message = toggleHint, !message.isEmpty else { return }
            toggleHintClearTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(3.5))
                guard !Task.isCancelled, self?.toggleHint == message else { return }
                self?.toggleHint = nil
            }
        }
    }


    private func sendDirect(_ action: PlayerCommand.Transport) -> Bool {
        let id = state.sourceBundleID
        guard PlayerCommand.hasTransport(id) else { return false }
        guard let script = PlayerCommand.transport(action, id: id) else { return true }
        guard observeSystem else { return true }
        if PlayerCommand.isBrowser(id), canControl, !PlayerCommand.authorized(id) { return false }
        guard !sendingToggle else { return true }
        if id == PlaybackDeck.spotify { spotifyRevision &+= 1 }
        sendingToggle = true
        pendingPlayer = id
        toggleHint = nil
        Task { [weak self] in
            let result = await Task.detached { PlayerCommand.failureCode(script, id: id) }.value
            guard let self else { return }
            pendingPlayer = nil
            sendingToggle = false
            lastProbe[id] = nil
            guard state.sourceBundleID == id else { return }
            if PlayerCommand.isBrowser(id) && (result.code == 12 || result.code == 8 || result.code == -600) {
                switch action {
                case .next:
                    PlayerCommand.postMediaKey(.next)
                    toggleHint = nil
                    refreshNowPlaying()
                    return
                case .previous:
                    PlayerCommand.postMediaKey(.previous)
                    toggleHint = nil
                    refreshNowPlaying()
                    return
                case .seek(let time):
                    if remoteBundleID == id {
                        setElapsedTimeFn?(Self.finiteNonNegative(time))
                        toggleHint = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                            self?.refreshNowPlaying()
                        }
                        return
                    }
                case .jump(let delta):
                    if remoteBundleID == id {
                        let base = Self.finiteNonNegative(state.elapsedTime)
                        let dur = Self.finiteNonNegative(state.duration)
                        let raw = max(0, base + delta)
                        let target = dur > 0 ? min(raw, dur) : raw
                        setElapsedTimeFn?(target)
                        toggleHint = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                            self?.refreshNowPlaying()
                        }
                        return
                    }
                }
            }
            toggleHint = result.message
            if result.message == nil { refreshNowPlaying() }
        }
        return true
    }

    func togglePlayPause() {
        guard observeSystem else { return }
        let id = state.sourceBundleID
        let pause = state.isPlaying

        // Priority 1 for browsers: native macOS MediaRemote (works even with JS from Apple Events OFF).
        if PlayerCommand.isBrowser(id) && remoteBundleID == id {
            _ = sendCommandFn?(MRCommand.togglePlayPause.rawValue, nil)
            toggleHint = nil
            if !pause { waitingForSilence.remove(id) }
            lastProbe[id] = Date()
            if let session = deck.sessions[id] {
                var player = session.reading(at: Date())
                player.isPlaying = !pause
                player.playbackRate = pause ? 0 : 1
                if pause {
                    waitingForSilence.insert(id)
                    deck.hold(id)
                }
                deck.update(player, outputOnly: session.outputOnly)
                publish()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.refreshNowPlaying()
            }
            return
        }

        if !canControl || id == PlaybackDeck.spotify || id == "org.videolan.vlc"
            || (PlayerCommand.webPlayers.contains(id) && PlayerCommand.authorized(id)) {
            guard !sendingToggle, let script = PlayerCommand.script(id: id, pause: pause),
                  !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else { return }
            if id == PlaybackDeck.spotify { spotifyRevision &+= 1 }
            sendingToggle = true
            toggleHint = nil
            pendingPlayer = id
            Task {
                let result = await Task.detached { PlayerCommand.failureCode(script, id: id) }.value
                sendingToggle = false
                pendingPlayer = nil
                if PlayerCommand.isBrowser(id) && (result.code == 12 || result.code == 8 || result.code == -600) {
                    PlayerCommand.postMediaKey(.playPause)
                    if state.sourceBundleID == id {
                        toggleHint = nil
                    }
                    if let session = deck.sessions[id] {
                        var player = session.reading(at: Date())
                        player.isPlaying = !pause
                        player.playbackRate = pause ? 0 : 1
                        if pause {
                            waitingForSilence.insert(id)
                            deck.hold(id)
                        }
                        deck.update(player, outputOnly: session.outputOnly)
                        publish()
                    }
                    return
                }
                guard result.message == nil, let session = deck.sessions[id] else {
                    if state.sourceBundleID == id { toggleHint = result.message }
                    return
                }
                if id == PlaybackDeck.spotify { deferSpotifyRefresh() }
                if !pause { waitingForSilence.remove(id) }
                lastProbe[id] = nil
                var player = session.reading(at: Date())
                player.isPlaying = !pause
                player.playbackRate = pause ? 0 : 1
                if pause {
                    waitingForSilence.insert(id)
                    if state.sourceBundleID == id {
                        deck.hold(id)
                    }
                }
                deck.update(player, outputOnly: session.outputOnly)
                publish()
            }
            return
        }
        guard canControl else { return }
        if sendMusic("playpause") { return }
        _ = sendCommandFn?(MRCommand.togglePlayPause.rawValue, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    func nextTrack() {
        guard state.hasMedia else { return }
        if sendDirect(.next) { return }
        guard canControl else { return }
        if sendMusic("next track") { return }
        _ = sendCommandFn?(MRCommand.nextTrack.rawValue, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    func previousTrack() {
        guard state.hasMedia else { return }
        if sendDirect(.previous) { return }
        guard canControl else { return }
        if sendMusic("previous track") { return }
        _ = sendCommandFn?(MRCommand.previousTrack.rawValue, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    func skipBackward(_ seconds: TimeInterval = 10) {
        if !seconds.isFinite { return }
        let id = state.sourceBundleID
        let target = max(state.elapsedTime - seconds, 0)
        if PlayerCommand.isBrowser(id) && remoteBundleID == id {
            seek(to: target)
            return
        }
        if sendDirect(.jump(-seconds)) { return }
        seek(to: target)
    }

    func skipForward(_ seconds: TimeInterval = 10) {
        if !seconds.isFinite { return }
        let id = state.sourceBundleID
        let target = state.duration > 0
            ? min(state.elapsedTime + seconds, state.duration)
            : state.elapsedTime + seconds
        if PlayerCommand.isBrowser(id) && remoteBundleID == id {
            seek(to: target)
            return
        }
        if sendDirect(.jump(seconds)) { return }
        seek(to: target)
    }

    func cancelScrubbing() {
        isScrubbing = false
        scrubID = nil
    }

    func beginScrubbing() {
        scrubID = state.sourceBundleID
        isScrubbing = true
    }

    func updateScrubbing(progress: Double) {
        guard scrubID == state.sourceBundleID, state.duration > 0 else { return }
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
        state.elapsedTime = clamped * state.duration
    }

    func endScrubbing(progress: Double) {
        guard isScrubbing else { return }
        defer { cancelScrubbing() }
        guard scrubID == state.sourceBundleID, state.duration > 0 else { return }
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
        seek(to: clamped * state.duration)
    }

    func seek(to time: TimeInterval) {
        guard canTransport else { return }
        let id = state.sourceBundleID
        let safeTime = Self.finiteNonNegative(time)
        let safeDuration = Self.finiteNonNegative(state.duration)
        let clamped = safeDuration > 0 ? min(safeTime, safeDuration) : safeTime
        state.elapsedTime = clamped
        deck.update(state)
        lastProbe[id] = Date()
        // Priority 1 for browsers: native macOS MediaRemote seek (works even with JS disabled).
        if PlayerCommand.isBrowser(id) && remoteBundleID == id {
            setElapsedTimeFn?(clamped)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refreshNowPlaying()
            }
            return
        }
        if sendDirect(.seek(clamped)) { return }
        if sendMusic("set player position to \(clamped)") { return }
        setElapsedTimeFn?(clamped)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    private func localFavoriteKey(bundleID: String, title: String, artist: String) -> String {
        "\(bundleID)|\(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())|\(artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    private func loadLocalFavorites() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.localFavoritesKey) ?? [])
    }

    private func saveLocalFavorites(_ favorites: Set<String>) {
        UserDefaults.standard.set(Array(favorites).sorted(), forKey: Self.localFavoritesKey)
    }

    private func isLocalFavorite(bundleID: String, title: String, artist: String) -> Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return loadLocalFavorites().contains(localFavoriteKey(bundleID: bundleID, title: title, artist: artist))
    }

    private func showTemporaryHint(_ message: String, seconds: Double = 2.2) {
        toggleHint = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if self?.toggleHint == message {
                self?.toggleHint = nil
            }
        }
    }

    func setPlaybackSpeed(_ rate: Double) {
        guard state.hasMedia, rate.isFinite, rate >= 0.5, rate <= 2.5 else { return }
        let targetBundle = state.sourceBundleID
        let targetTitle = state.title
        guard let script = PlayerCommand.playbackRateScript(id: targetBundle, rate: rate) else {
            return
        }
        Task { @MainActor [weak self] in
            let message = await Task.detached(priority: .userInitiated) {
                PlayerCommand.failure(script, id: targetBundle)
            }.value
            guard let self,
                  self.state.sourceBundleID == targetBundle,
                  self.state.title == targetTitle else { return }
            if let message {
                self.showTemporaryHint(message, seconds: 3.0)
            } else {
                self.playbackSpeed = rate
                self.toggleHint = nil
            }
        }
    }

    func toggleFavorite() {
        guard state.hasMedia else { return }
        // No favorites on browser/social video players.
        if currentPlatformTheme != nil { return }

        guard state.sourceBundleID == PlaybackDeck.music else {
            let key = localFavoriteKey(bundleID: state.sourceBundleID, title: state.title, artist: state.artist)
            var favorites = loadLocalFavorites()
            if favorites.contains(key) {
                favorites.remove(key)
                isCurrentTrackFavorited = false
                showTemporaryHint("Removed from Favorites")
            } else {
                favorites.insert(key)
                isCurrentTrackFavorited = true
                showTemporaryHint("Saved to Favorites")
            }
            saveLocalFavorites(favorites)
            return
        }
        guard UserDefaults.standard.bool(forKey: "allowMusicAutomation"), !musicAccessDenied else {
            toggleHint = "Enable Apple Music access in Settings"
            return
        }
        let targetBundle = state.sourceBundleID
        let targetTitle = state.title
        let script = """
        if application id "com.apple.Music" is not running then return "stopped"
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                if player state is stopped then return "stopped"
                try
                    set nextState to not (favorited of current track)
                    set favorited of current track to nextState
                    return nextState as text
                on error
                    try
                        set nextLoved to not (loved of current track)
                        set loved of current track to nextLoved
                        return nextLoved as text
                    on error
                        return "error"
                    end try
                end try
            end tell
        end timeout
        """
        Task { @MainActor [weak self] in
            let output = try? await ProcessRunner.runAsync(
                "/usr/bin/osascript",
                arguments: ["-e", script],
                timeout: 4,
                maxOutputBytes: 4096
            )
            guard let self,
                  self.state.sourceBundleID == targetBundle,
                  self.state.title == targetTitle else { return }
            guard let output, output.exitCode == 0 else {
                let errText = output.map { String(decoding: $0.stderr, as: UTF8.self) } ?? ""
                if errText.contains("-1743") || errText.contains("-1744") {
                    self.musicAccessDenied = true
                    self.toggleHint = "Allow Music in Privacy & Security → Automation"
                } else {
                    self.toggleHint = "Could not toggle favorite"
                }
                return
            }
            let raw = String(decoding: output.stdout, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if raw == "true" {
                self.isCurrentTrackFavorited = true
                self.toggleHint = nil
            } else if raw == "false" {
                self.isCurrentTrackFavorited = false
                self.toggleHint = nil
            }
        }
    }
}
