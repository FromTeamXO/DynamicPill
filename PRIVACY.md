# Permissions and local data

Dynamic Pill 3.16.0 has no analytics service or account requirement. The following features interact with macOS and other apps.

| Feature | Access and purpose |
| --- | --- |
| Clipboard History + Vision OCR | On by default for new profiles. Up to 50 recent entries stay in memory, including copied text, file references and image previews. Vision recognizes text locally. The app skips recognized sensitive pasteboard types, but unmarked secrets can still appear. Clear history and disable monitoring in Utilities before copying sensitive material. |
| File Shelf | Screenshot Auto-Stage and Download Finished Alerts start off. When enabled, these watch the screenshot location or Downloads for new items. Files staged in the tray can persist after quitting. Conversion and archive actions run locally. |
| Snippets and pinned apps | Text snippets and pinned app preferences persist in local user defaults. Snippets are plain text. Avoid storing credentials here. |
| Meeting Kit | Enabled by default. Checks camera and audio device activity. Muting an input affects its use across apps. The status checks do not record meetings. |
| Drives and power | USB / DMG mount alerts start on. The app observes mounted volumes and offers manual eject. Keep Awake prevents display sleep until turned off or the app quits. |
| Now Playing | Automation lets AppleScript read Apple Music metadata and control playback. MediaRemote and playback notifications supply information from compatible apps. On macOS 14.2 or later, the app also checks Core Audio output activity and matches player processes to running apps. For Safari, a private macOS function identifies the app responsible for a WebKit audio process. This fallback reads no audio samples or browser history. |
| Lyrics | Opening lyrics, changing tracks with lyrics open or refreshing can send the track title, artist, album and duration when available to [LRCLIB](https://lrclib.net). Dynamic Pill reuses cached results in `~/Library/Caches/DynamicPill/Lyrics` for 30 days and unsuccessful lookups for five minutes. These intervals determine when to check again, without guaranteeing deletion. |
| Artwork | Up to twelve recent covers per player and their title, artist, album and tint stay in memory. For uncached Music tracks, Dynamic Pill reads recent entries in Music’s local HTTP cache to match title, artist and album to an existing image. It never fetches the cached URL. If no image matches, Dynamic Pill checks the local Music library and in-memory covers for the same artist and album. No track details are sent to an artwork search service. Missing covers are retried with increasing delays. The cache clears when the app quits. |
| Direct player controls | Dynamic Pill sends fixed AppleScript commands through macOS to control Spotify and VLC or to run media controls in supported browsers. Automation access can be granted per app. |
| Swipes | Horizontal gestures request track changes. Vertical gestures adjust volume on the pill and switch players on the card stack. Track and volume gestures have independent switches. |
| Bluetooth audio | Dynamic Pill checks local System Information for Bluetooth battery levels on launch, connection and battery panel refresh. Device names and identifiers are matched in memory. This does not open an audio stream. |
| Galaxy Buds FE | With Bluetooth permission, Dynamic Pill briefly opens the connected, paired earbuds’ status service on connection, app launch, or battery panel refresh. It requests battery status locally, without scanning nearby devices or changing settings. |
| Equalizer | Live analysis runs only while hovering over the pill during playback. Music and Spotify use a player-specific audio tap. For other players a global Core Audio tap can receive system playback from **all apps**, including calls. It computes frequency levels in memory. It does not use the microphone or save audio files. Turn off **Audio-reactive bars on hover** in Modules to use animated bars without the audio tap. |
| Clock | The app reads the local mobiletimerd database and stopwatch preferences. Manage timers in Mac Clock. |
| AirDrop | The optional **Show incoming AirDrops** setting watches Downloads for new files and inspects transfer metadata. Sending files uses the system sharing service. |
| Battery | The app checks system power and CPU usage. CPU usage is an estimate of energy impact. Changing Energy Mode runs pmset for all power sources and may require administrator authorization. |
| Updates | Optional automatic daily checks or manual checks query `api.github.com` and `github.com` for the latest release metadata, checksum, and DMG using a standard `User-Agent` and local version comparison. No analytics or personal data is sent. |

## Spotify covers and timing

With Spotify Automation permission, Dynamic Pill checks the current track and playback position while Spotify is running. If the system has no cover, the app requests the artwork URL provided by Spotify from i.scdn.co using an ephemeral session. Recent covers are cached in memory.

## Browser control

The Safari permission check asks Safari for its window count. It does not inspect the contents of tabs. For direct playback control, Dynamic Pill runs JavaScript in the active tab of the front window in Safari or supported Chromium browsers. It looks for audio and video elements, checks their playback state and marks the paused element with its media source in the page. This lets the app confirm the same source before resuming. While macOS reports audio output, Dynamic Pill can periodically check authorized players for playback state, position and duration. For platform-specific player themes, Dynamic Pill can check the front tab and extract the host from its URL locally. Browser controls and playback speed depend on the active tab and its permissions.

Allowing JavaScript from Apple Events grants broader scripting access to authorized apps. You can disable it in the browser after use. You can also revoke an app’s Automation permission in macOS. Audio activity detection works separately from browser control and the optional equalizer tap.

Review or revoke permissions in **System Settings → Privacy & Security**. Remove personal filenames, media titles and account details before posting diagnostics.
