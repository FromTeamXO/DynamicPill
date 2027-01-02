# Release notes

## 3.17.0

- Added two-tier Notch interaction: hovering shows a refined **Live Glance** card (only active media, timer, meeting, or transfer with interactive wavy scrubber and capsule controls); tapping smoothly morphs along a unified Liquid Glass curve into the full workspace.
- Added **Play / Pause notifications** with artwork / browser platform tiles and elapsed/total timestamps (`0.28s` pause debounce avoids false alerts during track skips while keeping automatic track-change notifications off by default).
- Added customizable **1–5 Multi-Tap Actions** (Free plan: `1 tap` = Island, `2 taps` = compact **Mini Settings**, `3–5 taps` = any custom utility) and a `Teleprompter AI · PRO` preview card.
- Fixed Menu-Bar Pill overlays opening behind the popover (`.popUpMenu + 2..4`), auto-dismissed hosts when launching Teleprompter / Camera Mirror, upgraded Teleprompter on-overlay controls (Play/Pause, Restart, Speed, Size, Stealth, scroll nudging, drag handle, Hide/Stop), and anchored camera/focus overlays under the MacBook camera/notch even in Pill mode.
- Completed full **Shared / Notch / Pill** repo restructuring (`207` `.swift` files across `142` source + `65` 1:1 mirrored test files, zero empty dirs), added GitHub Community Standards files (MIT preserved), updated `ARCHITECTURE.md`, and redesigned `README.md` with animated Obsidian Titanium 3D SVGs.

## 3.15.0

- Choose a notch or menu bar layout, adjust automatic sizing, set display and fullscreen behavior, and customize the opening animation and cover-colored waveform.
- Reorder modules, detach supported panels, pin apps in the side dock and search Quick Actions from a dedicated Settings window.
- Use File Tray for conversions, ZIP and GIF tools. Search clipboard history with on-device OCR, save snippets and copy screen colors.
- Keep paused players available, switch cards, favorite Apple Music tracks and use supported browser playback speeds. Improve browser controls, lyrics matching and animated panel sizing.
- Configure HUD previews, modifier-key shortcuts, low-battery alerts, audio outputs, Keep Awake, screenshot staging, download alerts and drive ejection.
- Review Utilities after upgrading. Clipboard history, Meeting Kit and mount alerts default to on for new profiles. Screenshot staging and download alerts default to off.

Thanks to the contributor behind [pull request #8](https://github.com/FromTeamXO/DynamicPill/pull/8).

## 3.14.0

- Check GitHub for updates manually or daily and verify the downloaded DMG against its checksum.
- See Bluetooth headphone names and battery levels on connection. Check the Battery page for separate readings when available.
- Show Galaxy Buds FE charging indicators and hide unreliable case readings when both buds are out.
- Open Battery or Settings as a dedicated page. Close it to return to Music and File Tray.
- Recover missing Apple Music covers from the local cache and update pill colors from artwork.

- Added six tapered waveform bars and player-specific audio analysis for Apple Music and Spotify.
- Live analysis runs only on hover. The bars animate without microphone access.
- Removed Dynamic Pill’s microphone and camera badges. macOS privacy indicators remain visible.

## 3.13.0

- Show Spotify album artwork and matching colours in the pill and player. Cache recent covers and ignore late images from previous tracks.
- Follow Spotify’s playback position through seeks, pauses and repeats. Apply lyrics timing offsets even at the end of a file and return to the current line after manual scrolling.
- Control Spotify, VLC and supported browser players from their own cards. Use previous, next, ten-second jumps and seeking where supported. YouTube navigation depends on available player buttons.
- Require playback evidence before showing a browser activity. An open audio session alone no longer creates a browser card.
- Launch Music or Spotify directly from the idle Music tab. Use **••• → Connect player…** to grant Automation access per app.

## 3.12.0

- Open and close the lyrics drawer along the same path. Reverse it mid-animation without moving the top of the player.
- Retry missed lookups on reopen, simplify featured artist credits when needed and retain plain lyrics if a search fails. Limit response sizes, redirects and cache growth.
- Reduce background polling and redraw only the five music bars while the rest of the pill is stationary.
- Keep Music and File Tray in the panel. Manage timers in Mac Clock and follow active countdowns in the menu bar. The Clock control permission prompt has been removed.
- Include the merged fixes for tray file handling, audio analysis, sleep and wake, and subprocess handling. Enable Hardened Runtime for packaged builds.

## 3.11.0

- Follow timed lyrics from LRCLIB, seek by line on supported players and read plain lyrics when timing is unavailable.
- Switch between Music, Timer and File Tray tabs and pin the panel.
- Group Swift sources by feature and add lyrics tests.

## 3.10.5

- Keep recent Apple Music covers across repeats and brief stop/start events. Retry missing artwork and use a matching system cover when available.
- Expand the player and full panel from the pill’s position. Reverse the animation on a second click and skip it with Reduce Motion.
- Avoid overlapping window resize animations and retire the backup frame timer safely.

## 3.10.4

- Add a Safari access request and status check to Welcome & Permissions. Use the same macOS script runner as Music for direct player commands.

## 3.10.3

- Remove the dark outline around floating cards and verify playback state after direct controls.
- Add active-tab playback commands for Chrome, Edge and Brave. Distinguish browser scripting errors from denied Automation access.

## 3.10.2

- Stack players as floating cards. Swipe vertically on the stack to switch apps while keeping volume gestures on the menu bar pill.
- Add direct play/pause controls for Safari, Spotify and VLC. Keep the last directly paused player available for resuming.

## 3.10.1

- Detect Safari playback routed through the WebKit GPU process. This helps YouTube appear when Music is paused or another app is playing.
- The audio activity fallback requires macOS 14.2 or later. It groups tabs by browser and may show only the app name and icon.

## 3.10

- Show the active player when Music pauses. A badge counts simultaneous players. Click another card in the panel to switch sources.
- Show an app icon and name when a supported browser or player reports audio output without track information. Where direct control is unavailable, open the source app.

## 3.9.x

- Swipe horizontally over the pill or player to change tracks. The pill expands to show the previous or next button.
- Swipe vertically over the pill to adjust system volume. Enable and invert each gesture independently.
- Wait for Clock controls to become available and check fresh timer readings after pause, resume or reset.

## 3.9

- Renamed NotchIsland to Dynamic Pill and introduced a matte black capsule icon. Existing settings and tray files keep their original locations.

## 3.8

- Added a first-launch welcome window with optional Music, system audio, Clock and incoming AirDrop setup. Reopen it from the pill settings.
- Added an option to keep the battery percentage visible while idle on battery power.

## 3.7

- Combined live activities into a menu bar pill that adapts to available space. Hover reveals the track title and click opens a floating panel.
- Added artwork transitions, playback progress and audio-responsive bars with a fallback animation.
- Connected timer presets and playback-style controls to macOS Clock. Timer rings reflect running and paused states.
- Added drag-and-drop sharing, clipboard paste, AirDrop status and optional incoming transfer detection.
- Added a battery drawer with power details, energy modes and CPU usage. The idle pill shows battery percentage on external power, including when charging is paused.
