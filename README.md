<img src="Packaging/AppIcon.png" width="112" alt="">

# Dynamic Pill

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-DMG-13776D?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.15.0/Dynamic-Pill-3.15.0-arm64.dmg)

**Apple Silicon · macOS 14 or later** · [Release notes and checksum](https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.15.0)

Control music, follow lyrics, check timers and move files from the notch or menu bar on your Mac.

**New in 3.15.0** · Choose which activities appear, detach panels, search your clipboard, convert files and launch pinned apps. [Explore the workspace](#set-up-your-workspace) · [Privacy and permissions](PRIVACY.md)

![Dynamic Pill’s Notch and Liquid settings with automatic hardware detection and adjustable capsule size](docs/v3.15/notch.png)

[Install the app](#install-and-launch) · [Connect Spotify](#spotify-setup) · [Set up Safari](#safari-playback) · [Learn the gestures](#two-finger-swipes) · [Build from source](#build-from-source)

## Animated demos

These earlier recordings demonstrate the gestures. See the [3.15 screenshots](#screenshots) for the current layout.

Hover over the pill to reveal the song title. Move away to return to the compact player.

<img src="docs/hover.gif" width="356" alt="The pill expands from album art and music bars to show After the Rain, then contracts as the pointer leaves.">

| Switch players | Open synced lyrics |
| --- | --- |
| Click the card underneath to bring its controls forward, or swipe vertically with two fingers. | Click the speech bubble to follow the highlighted line. Click again to close the drawer. |
| <img src="docs/cards.gif" width="356" alt="The pointer selects Music behind Spotify, then switches back to Spotify."> | <img src="docs/lyrics.gif" width="356" alt="The lyrics drawer slides open, highlights successive lines in time with playback and retracts."> |

### Two-finger gestures

Rest the pointer on the menu bar pill and swipe with two fingers. The dots show which way to move.

| Change tracks | Adjust system volume |
| --- | --- |
| <img src="docs/track-swipe.gif" width="356" alt="Two fingers swipe right for the next track and left for the previous one."> | <img src="docs/volume-swipe.gif" width="356" alt="Two fingers swipe up and down while the pill displays the volume percentage."> |
| Swipe right for the next track or left for the previous one. | Swipe up to raise the volume or down to lower it. |

These are the default directions. [Customize the gestures](#two-finger-swipes) or swipe vertically over the card stack to switch players.

### Drag files onto the pill for AirDrop

Drag a file onto the pill and release when the outline turns blue. This adds the file to the File Tray. To send it, click **AirDrop** and choose a recipient in the macOS sharing window.

<img src="docs/airdrop.gif" width="356" alt="A cover image is dragged onto the pill. The File Tray opens with the file ready and the AirDrop button highlighted.">

*The demos use sample tracks and files with simulated pointer and trackpad gestures. [View still screenshots](#screenshots).*

## Screenshots

| Music panel | File Tray and Clipboard |
| --- | --- |
| ![Music panel with sample track and header controls](docs/v3.15/now-playing.png) | ![Empty file drop area with Files and Clipboard tabs](docs/v3.15/file-tray.png) |

| Choose your modules | Find a quick action |
| --- | --- |
| ![Order, enable and detach activities](docs/v3.15/modules.png) | ![Searchable Quick Actions window](docs/v3.15/actions.png) |

| Utilities and privacy switches | Gestures and HUD previews |
| --- | --- |
| ![Clipboard, screenshot and alert settings](docs/v3.15/utilities.png) | ![Shortcuts, HUD styles and gesture controls](docs/v3.15/controls.png) |

[Welcome screen](docs/v3.15/welcome.png) · [General settings](docs/v3.15/general.png)

These are app views rendered with sample playback and an empty tray. Device details and enabled switches can vary.

## Install and launch

1. [Download the 3.15.0 disk image](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.15.0/Dynamic-Pill-3.15.0-arm64.dmg) and open it.
2. Quit any older copy, drag **Dynamic Pill** into **Applications**, then eject the disk image.
3. Open **Dynamic Pill** from Applications. Choose your permissions and look for the pill in the menu bar.

This Apple Silicon build is ad hoc signed and has not been notarized by Apple. macOS may block it on first launch. No Terminal or Xcode is required for the DMG.

**Optional download check** — Download the [checksum file](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.15.0/Dynamic-Pill-3.15.0-arm64.dmg.sha256) alongside the DMG. From the folder containing both files, run `shasum -a 256 -c Dynamic-Pill-3.15.0-arm64.dmg.sha256`. If verification fails, discard the download.

### Update an existing install

Click the pill, choose **••• → About** and select **Check for Updates…**. Enable **Check for updates automatically** for daily checks. The in-app installer checks the DMG against the release’s SHA-256 file. If your version lacks this option, quit Dynamic Pill and follow the installation steps above.

### Build from source

The release build uses Xcode 27.3 with Swift 6.4.4. For source builds, use the main branch and open Terminal. For a fresh checkout, run the following commands. GitHub may ask you to sign in.

```sh
git clone https://github.com/FromTeamXO/DynamicPill.git "$HOME/DynamicPill" &&
cd "$HOME/DynamicPill" &&
swift test &&
./scripts/build.sh &&
open "dist/Dynamic Pill.app"
```

**Already cloned or unzipped the source?** In Terminal, type `cd` followed by a space, drag the folder containing `Package.swift` and `scripts` into Terminal, then press Return. Run the following from that folder.

```sh
swift test && ./scripts/build.sh && open "dist/Dynamic Pill.app"
```

If Swift reports `Could not find Package.swift`, run `pwd` to check your current folder. Run `ls Package.swift scripts/build.sh` to confirm both files are present before trying again.

If the compiler reports a missing `SwiftUIMacros` plugin, check that `xcode-select -p` points to the intended Xcode installation. Select the matching toolchain in Xcode settings or use the [prebuilt DMG](#install-and-launch) to skip compilation.

To keep the built app in Applications, quit it and drag **Dynamic Pill.app** from the **dist** folder into **Applications**.

Look for the pill near the notch or in the menu bar. The Dock icon is optional. Quit any older copy before launching a new build. The build script includes the Clock shortcut and permission descriptions that a bare Swift executable lacks.

The default build is ad hoc signed for local use. Set `SIGN_IDENTITY` to a signing identity from your keychain for a consistent development signature. Changing signatures can trigger new macOS permission prompts.

## First launch

Open **Welcome** and scroll to **Quick Permissions Checklist**. Connect only the players and services you use, then select **Mark Setup Complete**. Closing Settings keeps the pill running. Use the power button in the expanded header to quit.

**Privacy on first launch** · Clipboard History, Meeting Kit and USB / DMG Mount Alerts default to on for new profiles. Review **••• → Utilities** before copying sensitive information. Screenshot Auto-Stage and Download Finished Alerts start off. See [what each feature reads and stores](PRIVACY.md).

## Set up your workspace

Hover to reveal the workspace, then click to pin it. Select **•••** to open Settings.

| Pane | What to try |
| --- | --- |
| General | Switch between **Notch & Floating Capsule** and **Menu Bar**. Pick a display, hide in fullscreen, show the Dock icon or switch between fixed and automatic activity priority. |
| Notch & Liquid | Start with automatic hardware detection. Adjust the capsule, wing padding, expanded panel height and opening animation. Enable the under-notch wave for a strip of album color during playback. |
| Modules | Drag activities into order and disable ones you rarely use. Use **Detach** on Music, Clock & Timer or File Shelf to keep a separate window open. Configure lyrics and audio analysis here. |
| Quick Actions | Find a command by name or launch a pinned app. The magnifying glass in the header opens search. |
| Controls | Set shortcuts, double-tap a modifier key, invert swipes or preview a HUD style. Connect a desktop player here. |
| Power & Audio | Switch audio outputs, keep the display awake, show the idle battery percentage and set low-battery alerts for your Mac or supported peripherals. |
| Utilities | Configure clipboard history, screenshot staging, download and mount alerts, Meeting Kit, reusable snippets and app shortcuts. |
| About | Check for updates or change automatic checks. |

### Work with files and copied text

1. Drop files on the pill and open **File Tray → Files**. Right-click a file to see available conversions, ZIP or GIF actions. For sharing, select AirDrop and choose the recipient in macOS.
2. In **File Tray → Clipboard**, search recent items. For supported images, copy text recognized locally by Vision. Clear sensitive entries after use.
3. In **Utilities**, save frequently used text as snippets, pin apps for the side dock or pick a screen color to copy its hex value. The screenshot option stages new screenshots automatically.
4. For meetings, use the header indicators to check device use. Muting the microphone affects other apps using the same input. Check the selected device before joining a call.

## Using the pill

### Spotify setup

1. Open the Spotify desktop app and play a track.
2. Click the pill and choose **••• → Controls → Connect player… → Spotify**. Allow Dynamic Pill to control Spotify when macOS asks.
3. Open the **Music** tab. The player uses Spotify’s position to follow pauses, seeks and repeats. If macOS omits the cover, Dynamic Pill requests it from Spotify and keeps recent covers in memory.

**Seeing the Spotify logo instead of a cover?** Check **System Settings → Privacy & Security → Automation → Dynamic Pill → Spotify**. If Spotify is missing, open the desktop app and use **Connect player…** again. The logo stays visible when artwork is unavailable.

### Synced lyrics

Open the Music tab and click the speech bubble. Timed lyrics follow playback. Scroll to read ahead and the view returns to the current line after a short pause. Click a line to seek in supported players, or pin the panel to keep it visible. Some tracks have plain text only, are instrumental or have no lyrics available.

Close and reopen the lyrics drawer to retry a missing lookup. The lyrics button is enabled by default. You can hide it in **••• → Modules**. See [privacy details](PRIVACY.md) for the track information sent to LRCLIB.

### Switch players

Paused background players can stay available for quick switching. When several apps are playing, click a card behind the front player or swipe vertically over the stack. Up to two other cards appear behind the front player. Choose **More players** to reach the rest.

Pause Music to follow another active player. If you pause a browser video from the pill, select its card again to resume. Keep the same tab and video open.

Each browser gets one card. macOS 14.2 or later can identify some players by audio activity alone. You may see the app name and **Audio output** even when the page has no track details. A browser audio session alone no longer creates a card. Dynamic Pill looks for active Now Playing information or verifies playback in the selected tab. If the player offers **Open**, use the app’s own controls.

### Two-finger swipes

| Where | Gesture | Default action |
| --- | --- | --- |
| Menu bar pill | Up or down | Raise or lower system volume |
| Stack of cards | Up or down | Cycle to the next or previous player |
| Pill or player | Right or left | Skip to the next or previous track when supported |

In **••• → Controls → Two-Finger Swipes**, enable or invert **Tracks** and **Volume** independently. These preferences leave vertical card switching unchanged.

### Safari playback

1. Open Safari and start a video with sound. Keep its tab selected in the front Safari window.
2. Open the pill and choose **••• → Welcome → Safari & Web Video Speed → Request**. Allow Dynamic Pill to control Safari if prompted. Use **Check** to confirm access.
3. For direct browser scripting and playback speed, enable **Allow JavaScript from Apple Events** in **Safari → Settings → Developer**. If Developer is hidden, look under **Advanced → Show features for web developers**. This setting lets authorized apps run scripts on webpages. Enable it only if you accept that access. You can leave it off and control playback in Safari.
4. Dynamic Pill tries macOS media commands first where supported. Click the Safari card and press pause. To resume, press play on the same card.

**If Safari is missing from Automation**, open Safari first, then use **Request** or **Check**. For a denial, review **System Settings → Privacy & Security → Automation → Dynamic Pill → Safari**. The system audio permission is separate. If a command fails, select a tab with one active video or audio player. Embedded players, multiple streams and pages that replace the video can prevent control.

### Other players

When nothing is playing, open the **Music** tab and click **Music** or **Spotify** to launch that player. To connect a desktop app, open it first, then choose **••• → Controls → Connect player…**.

| Player | Available controls |
| --- | --- |
| [Spotify](#spotify-setup) and VLC | Previous, next, play/pause and ten-second jumps. Drag the progress bar when the duration is available. |
| [Safari](#safari-playback) and compatible Chromium browsers | Play/pause in the selected tab and ten-second jumps on seekable media. Previous and next use YouTube’s buttons when available. Direct controls require Automation and JavaScript from Apple Events. |
| Other apps | Playback controls depend on macOS Now Playing support. Choose **Open** to use the original app when direct controls are unavailable. |

### Activities

| Activity | What to try |
| --- | --- |
| [Music](docs/player.png) | Start playback, hover for the title, then click to scrub or skip. Artwork tints the pill. For streaming tracks, the player can recover missing covers from Music’s local cache using the exact song, artist and album. See [Waveform settings](#waveform-settings) for live audio options. |
| Bluetooth headphones | Connect a headset to see its name and a green check. If macOS reports charge, the pill shows a battery ring and percentage. The ring and percentage turn red at 20% or below. For separate earbuds it uses the lower reading. With one connected headset, open Battery for the main or separate earbud levels and case charge when macOS reports them. |
| Galaxy Buds FE | The earbud ring shows the lower bud charge. The case percentage appears beside it before the Mac battery. Click the battery group for separate Left, Right and Case readings. Lightning bolts mark components reporting that they are charging. Battery and Settings each replace the tabs until you click ×. Allow Bluetooth access when prompted. To see case charge, dock one bud, leave the lid open and click Refresh. The case reading hides when both buds are out. A dash means the device did not report that level. |
| Clock | Start, pause, resume or cancel timers in the Mac Clock app. The ring tracks remaining time and shows a pause symbol when paused. |
| File Tray | Drop files onto the pill or use **Paste** for copied files, text or images. Click the AirDrop icon on one file or **AirDrop All** for the whole tray, then choose a recipient. |
| Power | Click the battery readout to inspect the power source, charge status and high-CPU apps. A bolt means external power is connected, even when charging is on hold. |
| Crowded menu bar | The pill shrinks to icons as space runs out. Select **Icons only in compact pill** in General to keep it compact. macOS controls final placement. |

<img src="docs/power.png" width="235" alt="Idle on battery power and plugged in at 78 percent">

### Waveform settings

With **Audio-reactive bars** enabled, hover during playback to start live analysis. Dynamic Pill no longer uses the microphone. Moving away stops capture and keeps the six bars moving with playback timing. Open **••• → Modules → Music & Lyrics** to choose how they move.

- The **Audio-reactive bars on hover** setting isolates Apple Music or Spotify. Protected streams can leave the bars still. Other players use system-wide audio, including calls. macOS may show a purple privacy dot.
- Turn this option off for animated bars driven by playback timing without audio capture.

### Check headphone batteries

Click the battery group in the panel header. If your headset reports a single percentage, the Battery page shows that value. With separate earbud readings, the ring uses the lower charge. A red ring means 20% or less.

For Galaxy Buds FE, keep “Buds FE” in the device name, connect the paired earbuds to your Mac and allow Bluetooth access. Dock one earbud with the case open and click the refresh arrow. A missing case reading while wearing both earbuds is expected. The app only requests battery status.

## Compatibility and privacy

Dynamic Pill uses private macOS interfaces for media and brightness, and reads Clock’s local data format. OS updates can affect these features. Streaming services may supply silent audio. System audio analysis requires macOS 14.2 or later.

Read [Permissions and local data](PRIVACY.md) before enabling integrations. See [the release notes](CHANGELOG.md) and [development notes](CONTRIBUTING.md) for testing and packaging.
