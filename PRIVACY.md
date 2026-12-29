# Permissions and local data

Dynamic Pill 3.13.0 has no analytics service or account requirement. The following features interact with macOS and other apps.

| Feature | Access and purpose |
| --- | --- |
| Now Playing | Automation lets AppleScript read Apple Music metadata and control playback. MediaRemote and playback notifications supply information from compatible apps. On macOS 14.2 or later, the app also checks Core Audio output activity and matches player processes to running apps. For Safari, a private macOS function identifies the app responsible for a WebKit audio process. This fallback reads no audio samples or browser history. |
| Lyrics | Opening lyrics, changing tracks with lyrics open or refreshing can send the track title, artist, album and duration when available to [LRCLIB](https://lrclib.net). Dynamic Pill reuses cached results in `~/Library/Caches/DynamicPill/Lyrics` for 30 days and unsuccessful lookups for five minutes. These intervals determine when to check again, without guaranteeing deletion. |
| Artwork | Up to six recent Music covers and their title, artist, album and tint stay in memory. Missing covers are retried with increasing delays. The cache clears when the app quits. |
| Direct player controls | Dynamic Pill sends fixed AppleScript commands through macOS to control Spotify and VLC or to run media controls in supported browsers. Automation access can be granted per app. |
| Swipes | Horizontal gestures request track changes. Vertical gestures adjust volume on the pill and switch players on the card stack. Track and volume gestures have independent switches. |
| Equalizer | A global Core Audio tap can receive system playback from **all apps**, including calls. It computes frequency levels in memory. It does not use the microphone or save audio files. Deny system audio access to use animated fallback bars. |
| Microphone and camera indicators | The app checks device and process activity. These indicators are estimates. Use macOS privacy indicators for confirmation. |
| Clock | The app reads the local mobiletimerd database and stopwatch preferences. Manage timers in Mac Clock. |
| AirDrop | The optional **Show incoming AirDrops** setting watches Downloads for new files and inspects transfer metadata. Sending files uses the system sharing service. |
| Battery | The app checks system power and CPU usage. CPU usage is an estimate of energy impact. Changing Energy Mode runs pmset for all power sources and may require administrator authorization. |
| Updates | Optional automatic daily checks or manual checks query `api.github.com` and `github.com` for the latest release metadata, checksum, and DMG using a standard `User-Agent` and local version comparison. No analytics or personal data is sent. |

## Spotify covers and timing

With Spotify Automation permission, Dynamic Pill checks the current track and playback position while Spotify is running. If the system has no cover, the app requests the artwork URL provided by Spotify from i.scdn.co using an ephemeral session. Recent covers are cached in memory.

## Browser control

The Safari permission check asks Safari for its window count. It does not inspect the contents of tabs. For direct playback control, Dynamic Pill runs JavaScript in the active tab of the front window in Safari or supported Chromium browsers. It looks for audio and video elements, checks their playback state and marks the paused element with its media source in the page. This lets the app confirm the same source before resuming. While macOS reports audio output, Dynamic Pill can periodically check authorized players for playback state, position and duration. Browser scripts return these values or command success without sending the media URL or page text to Dynamic Pill.

Allowing JavaScript from Apple Events grants broader scripting access to authorized apps. You can disable it in the browser after use. You can also revoke an app’s Automation permission in macOS. Audio activity detection works separately from browser control and the optional equalizer tap.

Review or revoke permissions in **System Settings → Privacy & Security**. Remove personal filenames, media titles and account details before posting diagnostics.
