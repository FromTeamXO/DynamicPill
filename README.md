<img src="Packaging/AppIcon.png" width="112" alt="">

# Dynamic Pill

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-DMG-13776D?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.11.0/Dynamic-Pill-3.11.0-arm64.dmg)

**Apple Silicon · macOS 14 or later** · [Release notes and checksum](https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.11.0)

A compact macOS menu bar for music, Clock timers, AirDrop and power. Hover to reveal the track title. Click to open playback controls, adjust a timer or share files without switching apps.

![Dynamic Pill showing external power, a running and paused timer, and AirDrop in progress, completed and failed](docs/activities.png)

**New in 3.11.0** · Follow synced lyrics and jump to a line during playback. Music, Timer and File Tray now have separate tabs.

[Install the app](#install-and-launch) · [Set up Safari](#safari-playback) · [Learn the gestures](#two-finger-swipes) · [Build from source](#build-from-source)

## Screenshots

| Synced lyrics | Timer and File Tray |
| --- | --- |
| ![Music with sample synced lyrics](docs/live.png) | <img src="docs/timer.png" width="320" alt="Clock timer"><br><img src="docs/tray.png" width="320" alt="File Tray"> |

<details>
<summary>View the music player, welcome screen, settings and battery controls</summary>

| Music player | First launch |
| --- | --- |
| [![Compact player with artwork, track progress and playback controls](docs/player.png)](docs/player.png) | [![Welcome screen with optional permissions and idle battery preferences](docs/welcome.png)](docs/welcome.png) |

| Pill settings | Battery and energy modes |
| --- | --- |
| [![Track and volume swipe settings with separate inversion controls](docs/settings.png)](docs/settings.png) | [![Power adapter, charging status and available energy modes](docs/energy.png)](docs/energy.png) |

</details>

*Screenshots use sample music, files and device states. Select an image to see it at full size.*

## Install and launch

1. [Download the 3.11.0 disk image](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.11.0/Dynamic-Pill-3.11.0-arm64.dmg) and open it.
2. Quit any older copy, drag **Dynamic Pill** into **Applications**, then eject the disk image.
3. Open **Dynamic Pill** from Applications. Choose your permissions and look for the pill in the menu bar.

This Apple Silicon build is ad hoc signed and has not been notarized by Apple. macOS may block it on first launch. No Terminal or Xcode is required for the DMG.

**Optional download check** — Download the [checksum file](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.11.0/Dynamic-Pill-3.11.0-arm64.dmg.sha256) alongside the DMG. From the folder containing both files, run `shasum -a 256 -c Dynamic-Pill-3.11.0-arm64.dmg.sha256`. If verification fails, discard the download.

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

Look for the pill in the menu bar. The app has no Dock icon. Quit any older copy before launching a new build. The build script includes the Clock shortcut and permission descriptions that a bare Swift executable lacks.

The default build is ad hoc signed for local use. Set `SIGN_IDENTITY` to a signing identity from your keychain for a consistent development signature. Changing signatures can trigger new macOS permission prompts.

## First launch

Choose the integrations you want and click **Continue to menu bar**. Music automation and system audio analysis start off by default. Turn them on here even if you granted macOS access in an earlier version. You can leave everything off and enable features later in **••• → Welcome & Permissions**.

Select **Always show battery % when idle** from the pill settings to keep the charge level visible on battery power. The default shows it only on external power.

## Using the pill

### Synced lyrics

Open the Music tab and click the speech bubble. Timed lyrics follow playback. Click a line to seek in supported players, or pin the panel to keep it visible. Some tracks have plain text only, are instrumental or have no lyrics available.

The lyrics button is enabled by default. You can hide it from the ••• menu. See [privacy details](PRIVACY.md) for the track information sent to LRCLIB.

### Switch players

<img src="docs/cards.png" width="320" alt="Sample Safari stream with a selectable Music card behind it">

Pause Music while another app plays and the pill follows the active player.

When multiple apps play, a badge on the artwork shows how many are active. Click a card behind the front player to select it, or swipe vertically over the stack. If you pause a browser video from the pill, you can bring its card back to resume it. Keep the same tab and video open.

Each browser gets one card. macOS 14.2 or later can identify some players by audio activity alone. You may see the app name and **Audio output** even when the page has no track details. Silent streams can keep a card visible. If the player offers **Open**, use the app’s own controls.

### Two-finger swipes

| Where | Gesture | Default action |
| --- | --- | --- |
| Menu bar pill | Up or down | Raise or lower system volume |
| Stack of cards | Up or down | Cycle to the next or previous player |
| Pill or player | Right or left | Skip to the next or previous track when supported |

In **••• → Two-finger swipes**, enable or invert **Tracks** and **Volume** independently. These preferences leave vertical card switching unchanged.

### Safari playback

1. Open Safari and start a video with sound. Keep its tab selected in the front Safari window.
2. Open the pill and choose **••• → Welcome & Permissions → Safari playback → Request**. Allow Dynamic Pill to control Safari if prompted. Use **Check** to confirm access.
3. Direct video control also requires **Allow JavaScript from Apple Events** in **Safari → Settings → Developer**. If Developer is hidden, look under **Advanced → Show features for web developers**. This setting lets authorized apps run scripts on webpages. Enable it only if you accept that access. You can leave it off and control playback in Safari.
4. Click the Safari card and press pause. To resume, press play on the same card.

**If Safari is missing from Automation**, open Safari first, then use **Request** or **Check**. For a denial, review **System Settings → Privacy & Security → Automation → Dynamic Pill → Safari**. The system audio permission is separate. If a command fails, select a tab with one active video or audio player. Embedded players, multiple streams and pages that replace the video can prevent control.

### Other players

Dynamic Pill also includes direct play/pause commands for Spotify and VLC, plus active-tab commands for Chrome, Edge and Brave. Allow Automation for each app you want to control. Browser scripting support and settings vary. These additional integrations have not all been tested live.

### Activities

| Activity | What to try |
| --- | --- |
| Music | Start playback, hover for the title, then click to scrub or skip. Artwork tints the pill. The bars use a gentle fallback when playback audio is unavailable. |
| Clock | Start a timer in the Mac Clock app or [set up the shortcut](#clock-setup) for presets. The ring tracks remaining time and shows a pause symbol when paused. |
| File Tray | Drop files onto the pill or paste them into the panel. Select AirDrop and choose a recipient in the system sharing window. |
| Power | Click the battery readout to inspect the power source, charge status and high-CPU apps. A bolt means external power is connected, even when charging is on hold. |
| Crowded menu bar | The pill shrinks to icons as space runs out. Select **Icons only** in the panel menu to keep it compact. macOS controls final placement. |

<img src="docs/power.png" width="235" alt="Idle on battery power and plugged in at 78 percent">

## Clock setup

1. Open [Clock Minutes](Packaging/Clock%20Minutes.shortcut) from the local checkout in Shortcuts. Review the actions before adding it. Keep the name **Clock Minutes**.
2. Choose a duration in Dynamic Pill and press Play. Check that the timer appears in Clock.
3. Pause, resume and reset use matching installed shortcuts first, then try Clock through Accessibility. Review existing shortcuts with [these names](PRIVACY.md) before using the controls.

Wait for Clock to confirm a change before pressing another control. If a change fails, check the timer in Clock and review the shortcut names and Accessibility access.

If import fails, create **Clock Minutes** manually. Accept files as input, read the text from Shortcut Input, extract its number and pass that number to Clock’s **Start Timer** action in minutes. You can still start timers directly in Clock without the shortcut.

## Compatibility and privacy

Dynamic Pill uses private macOS interfaces for media and brightness, and reads Clock’s local data format. OS updates can affect these features. Clock button automation also depends on the language and layout of Clock. Streaming services may supply silent audio. System audio analysis requires macOS 14.2 or later.

Read [Permissions and local data](PRIVACY.md) before enabling integrations. See [the release notes](CHANGELOG.md) and [development notes](CONTRIBUTING.md) for testing and packaging.
