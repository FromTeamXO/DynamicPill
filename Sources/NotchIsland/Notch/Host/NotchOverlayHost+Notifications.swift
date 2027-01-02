import AppKit
import SwiftUI

@MainActor
extension NotchOverlayHost {
    func handleEventPopup(_ state: PillState) {
        let previous = previousActivity
        previousActivity = state

        // Track-change alerts are opt-in so songs don't spam notifications after every track.
        // Always update `lastNotifiedTrackTitle` when music plays so pause/resume or Bluetooth
        // banners temporarily clearing `state.title` never cause duplicate alerts for the same track.
        let isNewTrack: Bool
        if !state.title.isEmpty {
            if previous == nil {
                lastNotifiedTrackTitle = state.title
                isNewTrack = false
            } else if state.title != lastNotifiedTrackTitle {
                lastNotifiedTrackTitle = state.title
                isNewTrack = model.workspace.trackChangeAlertsEnabled
            } else {
                isNewTrack = false
            }
        } else {
            isNewTrack = false
        }

        // If a track-change notification is currently visible and artwork loaded asynchronously, swap it in.
        if !state.title.isEmpty,
           let art = state.art ?? model.media.state.artwork ?? model.media.state.sourceAppIcon {
            notificationDropdown.updateArtworkIfMatching(
                id: "track|\(state.title)",
                artwork: art,
                accent: state.accent
            )
        }

        let event: BriefStatus?
        let isTrackEvent: Bool
        if let notice = state.notice {
            event = notice
            isTrackEvent = false
        } else if let banner = state.batteryBanner {
            event = BriefStatus(symbol: banner.isConnected ? "bolt.fill" : "battery.50",
                                text: banner.isConnected ? "Charging" : "On Battery",
                                color: banner.isConnected ? .green : .orange)
            isTrackEvent = false
        } else if let headphones = state.headphone {
            let battery = headphones.battery.map { " · \($0)%" } ?? ""
            event = BriefStatus(symbol: headphones.symbol, text: headphones.name + battery, color: .cyan)
            isTrackEvent = false
        } else if let previous, state.transfer, state.transfer != previous.transfer || state.transferStatus != previous.transferStatus {
            let label: String
            switch state.transferStatus {
            case .active: label = "File transfer started"
            case .complete: label = "File transfer complete"
            case .failed: label = "File transfer failed"
            }
            event = BriefStatus(symbol: "tray.and.arrow.down", text: label, color: .cyan)
            isTrackEvent = false
        } else if isNewTrack {
            event = BriefStatus(symbol: "music.note", text: state.title, color: state.accent)
            isTrackEvent = true
        } else if let previous, state.timer != nil, previous.timer == nil {
            event = BriefStatus(symbol: "timer", text: state.timer ?? "", color: .orange)
            isTrackEvent = false
        } else {
            event = nil
            isTrackEvent = false
        }

        guard event != lastEvent else { return }
        lastEvent = event
        guard let event else { return }

        let alertPriority: AlertPriority = (state.notice?.symbol == "bolt.fill" && state.notice?.color == .red) ? .critical : .normal
        guard !model.quietHours.shouldSuppressAlert(priority: alertPriority) else { return }

        let alertCategory: AlertCategory? = {
            if state.notice != nil, let explicit = model.activeNoticeCategory {
                return explicit
            }
            if isTrackEvent { return .trackChange }
            if state.headphone != nil { return .bluetooth }
            if state.batteryBanner != nil { return .battery }
            if event.symbol == "timer" { return .focusTimer }
            return nil
        }()
        if let alertCategory, !model.haptics.isAlertEnabled(alertCategory) {
            return
        }

        let module: WorkspaceModuleID? = {
            if state.notice != nil {
                return model.activeNoticeModule
            }
            if state.batteryBanner != nil { return .power }
            if event.symbol == "tray.and.arrow.down" { return .fileTray }
            if event.symbol == "timer" { return .clock }
            return .music
        }()
        if let module {
            guard model.workspace.shouldShowTransientAlert(for: module,
                isFullscreenHidden: isFullscreenHidden, isDragActive: model.isDragActive,
                isCommandEntryActive: model.isCommandEntryActive) else { return }
        }
        guard isStarted, !isFullscreenHidden, !powerLifecycle.isSuspended,
              !model.isDragActive, !model.isCommandEntryActive, stateMachine.phase == .closed,
              let display = resolveTargetDisplay(for: expandedDisplayID) else { return }

        pendingEventTask?.cancel()
        pendingEventTask = nil
        let anchor = capsulePanels[display.id]?.frame
            ?? anchorRect(for: display, metrics: resolvedMetrics(for: display))
        let metrics = resolvedMetrics(for: display)
        let reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard let screen = DisplayResolver.screen(for: display.id) else { return }

        let isLevelNotice = state.notice != nil && (event.symbol.hasPrefix("speaker.") || event.symbol == "sun.max.fill")
        let levelProgress: Double? = isLevelNotice ? {
            if event.text == "Muted" { return 0 }
            let numeric = Double(event.text.replacingOccurrences(of: "%", with: ""))
            return numeric.map { min(1.0, max(0.0, $0 / 100.0)) }
        }() : nil

        let batteryPercent: Int? = {
            if let banner = state.batteryBanner { return banner.percentage }
            if let headphones = state.headphone { return headphones.battery }
            return nil
        }()

        let badgeText: String? = {
            if isLevelNotice { return event.text }
            if batteryPercent != nil { return nil }
            if state.headphone != nil { return "BT" }
            return nil
        }()

        let titleText: String = {
            if isLevelNotice {
                return event.symbol == "sun.max.fill" ? "Brightness" : "Volume"
            }
            if let headphones = state.headphone { return headphones.name }
            return event.text.isEmpty ? "Notification" : event.text
        }()

        let subtitleText: String? = {
            if isTrackEvent {
                let artist = model.media.state.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let source = model.media.state.sourceAppName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !artist.isEmpty { return artist }
                return source.isEmpty ? "Now Playing" : source
            }
            if let headphones = state.headphone {
                var parts: [String] = ["Connected"]
                if let details = headphones.details {
                    if let left = details.left { parts.append("L \(left)%") }
                    if let right = details.right { parts.append("R \(right)%") }
                    if let enclosure = details.enclosure { parts.append("Case \(enclosure)%") }
                }
                return parts.joined(separator: " · ")
            }
            return nil
        }()

        let artwork: NSImage? = isTrackEvent
            ? (state.art ?? model.media.state.artwork ?? model.media.state.sourceAppIcon)
            : nil

        let payloadID = isTrackEvent
            ? "track|\(state.title)"
            : "\(event.symbol)|\(titleText)|\(subtitleText ?? "")|\(batteryPercent.map(String.init) ?? badgeText ?? "")"

        let payload = NotificationDropdownPayload(
            id: payloadID,
            iconName: event.symbol,
            iconColor: event.color,
            artwork: artwork,
            title: titleText,
            subtitle: subtitleText,
            badgeText: badgeText,
            badgeColor: event.color,
            batteryPercent: batteryPercent,
            progress: levelProgress
        )

        let openTab: ActivityTab? = event.symbol == "tray.and.arrow.down" ? .fileTray
            : event.symbol == "timer" ? .clock
            : (isTrackEvent || state.headphone != nil) ? .music : nil

        let waveVisible = model.workspace.isEnabled(.music)
            && model.workspace.underNotchWaveformEnabled
            && model.media.state.isPlaying
            && model.media.state.hasMedia
        let verticalGap: CGFloat = waveVisible ? 19 : 10
        let duration: TimeInterval = isTrackEvent ? 3.2 : (state.headphone != nil ? 3.0 : (isLevelNotice ? 1.8 : 2.6))

        let showDropdown: @MainActor () -> Void = { [weak self] in
            guard let self, self.isStarted, !self.isFullscreenHidden,
                  !self.powerLifecycle.isSuspended, self.stateMachine.phase == .closed else { return }
            self.notificationDropdown.show(
                payload: payload,
                on: screen,
                capsuleRect: anchor,
                verticalGap: verticalGap,
                autoHideAfter: duration,
                onTap: { [weak self] in
                    self?.notificationDropdown.hide()
                    self?.showPanel(tab: openTab, reason: .click)
                }
            )
        }

        if !notificationDropdown.isVisible,
           !isLevelNotice,
           model.workspace.liquidRevealEnabled && !reducedMotion,
           let theme = LiquidGlowTheme.forStyle(model.workspace.liquidGlowStyle) {
            liquidSplash.play(
                on: screen,
                capsuleRect: anchor,
                cornerRadius: metrics.cornerRadius,
                theme: theme,
                reducedMotion: false
            )
            pendingEventTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(70))
                guard !Task.isCancelled, let self else { return }
                self.pendingEventTask = nil
                showDropdown()
            }
        } else {
            showDropdown()
        }
    }

    func handleMediaStateForPlaybackNotification(_ mediaState: NowPlayingState) {
        guard isStarted, !powerLifecycle.isSuspended else { return }
        let platform = model.media.currentPlatformTheme

        // Swap in asynchronously loaded artwork if this playback alert is currently visible.
        if let activeID = activePlaybackNotifyID,
           let art = mediaState.artwork ?? platform.map({ PlatformTileCache.tile(for: $0, side: 40) }) ?? mediaState.sourceAppIcon {
            notificationDropdown.updateArtworkIfMatching(
                id: activeID,
                artwork: art,
                accent: platform?.primaryColor ?? mediaState.accentColor
            )
        }

        let decision = playbackTransitionDetector.ingest(
            state: mediaState,
            platformDisplayName: platform?.displayName
        )

        switch decision {
        case .none:
            return
        case .cancelPendingPause:
            pendingPauseNotifyTask?.cancel()
            pendingPauseNotifyTask = nil
        case .emitPlayed(let event):
            pendingPauseNotifyTask?.cancel()
            pendingPauseNotifyTask = nil
            presentPlaybackNotification(event: event, state: mediaState, platform: platform)
        case .schedulePause(_, let delay):
            pendingPauseNotifyTask?.cancel()
            pendingPauseNotifyTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self else { return }
                self.pendingPauseNotifyTask = nil
                guard let confirmed = self.playbackTransitionDetector.confirmPendingPause() else { return }
                let latestState = self.model.media.state
                let latestPlatform = self.model.media.currentPlatformTheme
                self.presentPlaybackNotification(event: confirmed, state: latestState, platform: latestPlatform)
            }
        }
    }

    private func presentPlaybackNotification(
        event: PlaybackTransitionEvent,
        state mediaState: NowPlayingState,
        platform: MediaPlatformTheme?
    ) {
        guard isStarted,
              !isFullscreenHidden,
              !powerLifecycle.isSuspended,
              !model.isDragActive,
              !model.isCommandEntryActive,
              stateMachine.phase == .closed,
              model.workspace.isEnabled(.music),
              model.workspace.playbackStateAlertsEnabled,
              model.haptics.isAlertEnabled(.playbackState),
              !model.quietHours.shouldSuppressAlert(priority: .normal),
              model.workspace.shouldShowTransientAlert(
                  for: .music,
                  isFullscreenHidden: isFullscreenHidden,
                  isDragActive: model.isDragActive,
                  isCommandEntryActive: model.isCommandEntryActive
              ),
              let display = resolveTargetDisplay(for: expandedDisplayID),
              let screen = DisplayResolver.screen(for: display.id) else {
            return
        }

        let anchor = capsulePanels[display.id]?.frame
            ?? anchorRect(for: display, metrics: resolvedMetrics(for: display))
        let accent = platform.map { PremiumPalette.calmAccent(from: $0.primaryColor) }
            ?? PremiumPalette.calmAccent(from: mediaState.accentColor, fallback: PremiumPalette.pearl)
        let artwork: NSImage? = {
            if let platform { return PlatformTileCache.tile(for: platform, side: 40) }
            return mediaState.artwork ?? mediaState.sourceAppIcon
        }()
        let subtitle = PlaybackDisplayFormatter.notificationSubtitle(for: event)
        let payloadID = event.notificationID
        activePlaybackNotifyID = payloadID

        let payload = NotificationDropdownPayload(
            id: payloadID,
            iconName: event.isPlaying ? "play.fill" : "pause.fill",
            iconColor: accent,
            artwork: artwork,
            title: event.title,
            subtitle: subtitle,
            badgeText: nil,
            badgeColor: accent,
            batteryPercent: nil,
            progress: nil,
            eyebrowOverride: event.isPlaying ? "PLAYING" : "PAUSED",
            isPlaying: event.isPlaying
        )

        let waveVisible = model.workspace.isEnabled(.music)
            && model.workspace.underNotchWaveformEnabled
            && model.globalAudioOutput.isAudioOutputActive
        let verticalGap: CGFloat = waveVisible ? 19 : 10

        notificationDropdown.show(
            payload: payload,
            on: screen,
            capsuleRect: anchor,
            verticalGap: verticalGap,
            autoHideAfter: 2.6,
            onTap: { [weak self] in
                self?.notificationDropdown.hide()
                self?.showPanel(tab: .music, reason: .click)
            }
        )
    }

    func dismissEventPopup() {
        pendingEventTask?.cancel()
        pendingEventTask = nil
        activePlaybackNotifyID = nil
        notificationDropdown.hide()
    }
}
