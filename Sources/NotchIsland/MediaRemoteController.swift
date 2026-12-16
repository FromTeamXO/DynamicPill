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
        guard duration > 0 else { return 0 }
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

    private var baseElapsed: TimeInterval = 0
    private var infoTimestamp: Date?
    private var lastArtworkData: Data?
    private var cachedArtwork: NSImage?
    private var cachedAccent: Color = ArtworkColorExtractor.defaultAccent
    private var lastTrackKey: String = ""
    private(set) var isScrubbing = false
    private var tickCount = 0
    nonisolated(unsafe) private var tickTimer: Timer?
    nonisolated(unsafe) private var notificationTokens: [NSObjectProtocol] = []

    private enum MRCommand: UInt32 {
        case play = 0
        case pause = 1
        case togglePlayPause = 2
        case nextTrack = 4
        case previousTrack = 5
    }

    init(observeSystem: Bool = true) {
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
        setupNotifications()
        refreshNowPlaying()
        startTimer()
    }

    nonisolated(unsafe) private var musicToken: NSObjectProtocol?

    deinit {
        if let musicToken { DistributedNotificationCenter.default().removeObserver(musicToken) }
        tickTimer?.invalidate()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func receiveMusicEvent(status: String?, title: String, artist: String, duration: Double) {
        let playing = status == "Playing"
        // An in-flight pre-notification read must not undo a newer
        // pause, track change or explicit seek.
        musicRevision &+= 1
        if status == "Stopped" {
            notificationOnly = false
            releaseMusic()
        } else if status == "Paused" && musicActive {
            updateLiveElapsed()
            state.isPlaying = false
            state.playbackRate = 0
        } else if playing && !title.isEmpty && (!musicActive || title != state.title || artist != state.artist) {
            notificationOnly = true
            musicActive = true
            baseElapsed = 0
            infoTimestamp = Date()
            state = NowPlayingState(title: title, artist: artist, duration: duration,
                                    playbackRate: 1, isPlaying: true)
            lastTrackKey = "\(title)|\(artist)"
            trackChangeToken += 1
        } else if playing && musicActive && !state.isPlaying {
            baseElapsed = state.elapsedTime
            infoTimestamp = Date()
            state.playbackRate = 1
            state.isPlaying = true
            trackChangeToken += 1
        }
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
        tickTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateLiveElapsed()
                self.tickCount += 1
                if self.tickCount % 15 == 0 {
                    self.refreshNowPlaying()
                }
            }
        }
    }

    private let musicQueue = DispatchQueue(label: "NotchIsland.Music", qos: .userInitiated)
    private var notificationOnly = false
    private var pollingMusic = false
    private(set) var tempo = 0.0
    private(set) var musicActive = false
    private var remotePlaying = false
    private var remoteTitle = ""
    private var remoteBundleID = ""
    private var remoteAppName = ""
    private var musicFailures = 0
    private var musicRevision = 0
    private var retryAfter = Date.distantPast

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    func openMusicApp() {
        if state.hasMedia && !state.sourceBundleID.isEmpty {
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: state.sourceBundleID).first {
                running.activate()
                return
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: state.sourceBundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first {
            running.activate()
            return
        }
        if let spotify = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first,
           state.hasMedia {
            spotify.activate()
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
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

    private var musicArtworkKey = ""

    func refreshNowPlaying() {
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
            pollMusic()
            infoFn?(DispatchQueue.main) { [weak self] info in
                Task { @MainActor [weak self] in
                    self?.handleMediaRemoteUpdate(bundleID: "", appName: "", playing: false, info: info)
                }
            }
        }
    }

    private func handleMediaRemoteUpdate(bundleID: String, appName: String, playing: Bool, info: [String: Any]) {
        remoteBundleID = bundleID
        remoteAppName = appName
        remotePlaying = playing
        remoteTitle = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? ""

        let hasExplicitClient = !bundleID.isEmpty
        let isMusicClient = hasExplicitClient
            ? (bundleID == "com.apple.Music")
            : ((info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? Bool) ?? false)

        if !isMusicClient && !remoteTitle.isEmpty {
            // Browser or external player is actively publishing NowPlaying metadata.
            musicActive = false
            notificationOnly = false
            musicArtworkKey = ""
            musicRevision &+= 1
            apply(info: info)
            return
        }

        pollMusic()
        if !musicActive || musicAccessDenied {
            apply(info: info)
        }
    }

    private func pollMusic() {
        guard UserDefaults.standard.bool(forKey: "allowMusicAutomation"), !pollingMusic else { return }
        if !remoteBundleID.isEmpty && remoteBundleID != "com.apple.Music" && !remoteTitle.isEmpty {
            musicActive = false
            notificationOnly = false
            musicArtworkKey = ""
            return
        }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            releaseMusic()
            return
        }
        guard Date() >= retryAfter else { return }
        pollingMusic = true
        let revision = musicRevision
        let cachedKey = musicArtworkKey
        musicQueue.async { [weak self] in
            let result = MusicSnapshot.read(cachedKey: cachedKey)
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
            if !notificationOnly { releaseMusic() }
        case .failed:
            musicFailures += 1
            if musicFailures >= 3 && !notificationOnly { releaseMusic() }
        case .stopped:
            musicAccessDenied = false
            releaseMusic()
        case .track(let track):
            tempo = track.bpm
            if musicAccessDenied { musicAccessDenied = false }
            notificationOnly = false
            musicFailures = 0
            guard track.playing || remoteBundleID.isEmpty || remoteBundleID == "com.apple.Music" || remoteTitle.isEmpty else {
                musicActive = false
                return
            }
            guard track.playing || !remotePlaying || remoteTitle.isEmpty || remoteTitle == track.title else {
                releaseMusic()
                return
            }
            let resumed = track.playing && !state.isPlaying
            musicActive = true
            if track.key != musicArtworkKey {
                musicArtworkKey = track.key
                cachedArtwork = track.art.flatMap { NSImage(data: $0) }
                cachedAccent = ArtworkColorExtractor.extractAccent(from: cachedArtwork)
                lastArtworkData = nil
            }
            baseElapsed = track.position
            infoTimestamp = track.date
            let elapsed = computeCurrentElapsed(base: track.position, timestamp: track.date,
                rate: 1, duration: track.duration, isPlaying: track.playing)
            let musicIcon = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first?.icon
            state = NowPlayingState(title: track.title, artist: track.artist, album: track.album,
                artwork: cachedArtwork, sourceBundleID: "com.apple.Music", sourceAppName: "Music",
                sourceAppIcon: musicIcon, accentColor: cachedAccent, duration: track.duration,
                elapsedTime: isScrubbing ? state.elapsedTime : elapsed,
                playbackRate: track.playing ? 1 : 0, isPlaying: track.playing)
            if resumed || lastTrackKey != track.key {
                lastTrackKey = track.key
                if track.playing { trackChangeToken += 1 }
            }
        }
    }

    func receiveExternalMedia(title: String, artist: String = "", bundleID: String, appName: String,
                              appIcon: NSImage? = nil, duration: TimeInterval = 0, playing: Bool = true) {
        releaseMusic()
        remoteBundleID = bundleID
        remoteAppName = appName
        remoteTitle = title
        remotePlaying = playing
        let accent = ArtworkColorExtractor.extractAccent(from: appIcon)
        state = NowPlayingState(title: title, artist: artist, artwork: nil,
                                sourceBundleID: bundleID, sourceAppName: appName,
                                sourceAppIcon: appIcon, accentColor: accent,
                                duration: duration, playbackRate: playing ? 1 : 0, isPlaying: playing)
    }

    private func releaseMusic() {
        guard musicActive else { return }
        musicActive = false
        notificationOnly = false
        musicArtworkKey = ""
        apply(info: [:])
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

    private func apply(info: [String: Any]) {
        let title = (info["kMRMediaRemoteNowPlayingInfoTitle"] as? String) ?? ""
        let artist = (info["kMRMediaRemoteNowPlayingInfoArtist"] as? String) ?? ""
        let album = (info["kMRMediaRemoteNowPlayingInfoAlbum"] as? String) ?? ""
        let duration = (info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double) ?? 0
        let elapsed = (info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double) ?? 0
        let rate = (info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double) ?? 0
        let timestamp = info["kMRMediaRemoteNowPlayingInfoTimestamp"] as? Date
        let isMusicFlag = (info["kMRMediaRemoteNowPlayingInfoIsMusicApp"] as? Bool) ?? false
        let bundleID = !remoteBundleID.isEmpty ? remoteBundleID : (isMusicFlag ? "com.apple.Music" : "")
        let runningSource = bundleID.isEmpty ? nil : NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let sourceName = !remoteAppName.isEmpty ? remoteAppName : (runningSource?.localizedName ?? "")
        let sourceIcon: NSImage? = runningSource?.icon ?? (bundleID.isEmpty ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) })

        if let artworkData = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data {
            if artworkData != lastArtworkData {
                lastArtworkData = artworkData
                let image = NSImage(data: artworkData)
                cachedArtwork = image
                cachedAccent = ArtworkColorExtractor.extractAccent(from: image)
            }
        } else if title.isEmpty || title != state.title || artist != state.artist {
            lastArtworkData = nil
            cachedArtwork = nil
            cachedAccent = ArtworkColorExtractor.extractAccent(from: sourceIcon)
        }

        baseElapsed = elapsed
        infoTimestamp = timestamp ?? Date()

        let newTrackKey = "\(title)|\(artist)"
        let trackChanged = !title.isEmpty && newTrackKey != lastTrackKey
        if !title.isEmpty {
            lastTrackKey = newTrackKey
        } else {
            lastTrackKey = ""
        }

        state.title = title
        state.artist = artist
        state.album = album
        state.artwork = cachedArtwork
        state.sourceBundleID = bundleID
        state.sourceAppName = sourceName
        state.sourceAppIcon = sourceIcon
        state.accentColor = cachedAccent
        state.duration = duration
        state.playbackRate = rate
        state.isPlaying = !title.isEmpty && (rate > 0 || remotePlaying)
        if !isScrubbing {
            state.elapsedTime = computeCurrentElapsed(
                base: elapsed,
                timestamp: timestamp,
                rate: rate,
                duration: duration,
                isPlaying: state.isPlaying
            )
        }

        if trackChanged {
            trackChangeToken += 1
        }
    }

    func updateLiveElapsed() {
        guard state.hasMedia, state.isPlaying, !isScrubbing else { return }
        state.elapsedTime = computeCurrentElapsed(
            base: baseElapsed,
            timestamp: infoTimestamp,
            rate: state.playbackRate > 0 ? state.playbackRate : 1.0,
            duration: state.duration,
            isPlaying: state.isPlaying
        )
    }

    private func computeCurrentElapsed(
        base: TimeInterval,
        timestamp: Date?,
        rate: Double,
        duration: TimeInterval,
        isPlaying: Bool
    ) -> TimeInterval {
        var current = base
        if isPlaying, let timestamp, rate > 0 {
            current += Date().timeIntervalSince(timestamp) * rate
        }
        if duration > 0 {
            return min(max(current, 0), duration)
        }
        return max(current, 0)
    }

    func togglePlayPause() {
        if sendMusic("playpause") { return }
        _ = sendCommandFn?(MRCommand.togglePlayPause.rawValue, nil)
        if state.hasMedia { state.isPlaying.toggle() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    func nextTrack() {
        if sendMusic("next track") { return }
        _ = sendCommandFn?(MRCommand.nextTrack.rawValue, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    func previousTrack() {
        if sendMusic("previous track") { return }
        _ = sendCommandFn?(MRCommand.previousTrack.rawValue, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refreshNowPlaying()
        }
    }

    func skipBackward(_ seconds: TimeInterval = 10) {
        let target = max(state.elapsedTime - seconds, 0)
        seek(to: target)
    }

    func skipForward(_ seconds: TimeInterval = 10) {
        let target = state.duration > 0
            ? min(state.elapsedTime + seconds, state.duration)
            : state.elapsedTime + seconds
        seek(to: target)
    }

    func beginScrubbing() {
        isScrubbing = true
    }

    func updateScrubbing(progress: Double) {
        guard state.duration > 0 else { return }
        let clamped = min(max(progress, 0), 1)
        state.elapsedTime = clamped * state.duration
    }

    func endScrubbing(progress: Double) {
        isScrubbing = false
        guard state.duration > 0 else { return }
        let clamped = min(max(progress, 0), 1)
        seek(to: clamped * state.duration)
    }

    func seek(to time: TimeInterval) {
        let clamped = state.duration > 0 ? min(max(time, 0), state.duration) : max(time, 0)
        baseElapsed = clamped
        infoTimestamp = Date()
        state.elapsedTime = clamped
        if sendMusic("set player position to \(clamped)") { return }
        setElapsedTimeFn?(clamped)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.refreshNowPlaying()
        }
    }
}
