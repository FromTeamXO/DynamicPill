<img src="Packaging/AppIcon.png" width="112" alt="">

# Dynamic Pill

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-DMG-13776D?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.10.1/Dynamic-Pill-3.10.1-arm64.dmg)

**Apple Silicon · macOS 14 or later** · [Release notes and checksum](https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.10.1)

A compact macOS menu bar for music, Clock timers, AirDrop and power. Hover to reveal the track title. Click to open playback controls, adjust a timer or share files without switching apps.

![Dynamic Pill showing external power, a running and paused timer, and AirDrop in progress, completed and failed](docs/activities.png)

**Version 3.10.1** · macOS 14+ · Swift 6 · SwiftUI and AppKit

## Screenshots

| Live Activities | File Tray |
| --- | --- |
| [![Playback controls and a running 25-minute Clock timer](docs/live.png)](docs/live.png) | [![Paused timer and two files ready to share with AirDrop](docs/tray.png)](docs/tray.png) |

<details>
<summary>View the music player, welcome screen, settings and battery controls</summary>

| Music player | First launch |
| --- | --- |
| [![Compact player with artwork, track progress and playback controls](docs/player.png)](docs/player.png) | [![Welcome screen with optional permissions and idle battery preferences](docs/welcome.png)](docs/welcome.png) |

| Pill settings | Battery and energy modes |
| --- | --- |
| [![Idle battery percentage, icons-only mode and incoming AirDrop settings](docs/settings.png)](docs/settings.png) | [![Power adapter, charging status and available energy modes](docs/energy.png)](docs/energy.png) |

</details>

*Screenshots use sample music, files and device states. Select an image to see it at full size.*

## Install and launch

1. [Download the 3.10.1 disk image](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.10.1/Dynamic-Pill-3.10.1-arm64.dmg) and open it.
2. Quit any older copy, drag **Dynamic Pill** into **Applications**, then eject the disk image.
3. Open **Dynamic Pill** from Applications. Choose your permissions and look for the pill in the menu bar.

This Apple Silicon build is ad hoc signed and has not been notarized by Apple. macOS may block it on first launch. No Terminal or Xcode is required for the DMG.

### Build from source

With Xcode 16 or newer selected, open Terminal. For a fresh checkout, run the following commands. GitHub may ask you to sign in.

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

To keep the built app in Applications, quit it and drag **Dynamic Pill.app** from the **dist** folder into **Applications**.

Look for the pill in the menu bar. The app has no Dock icon. Quit any older copy before launching a new build. The build script includes the Clock shortcut and permission descriptions that a bare Swift executable lacks.

The default build is ad hoc signed for local use. Set `SIGN_IDENTITY` to a signing identity from your keychain for a consistent development signature. Changing signatures can trigger new macOS permission prompts.

## First launch

Choose the integrations you want and click **Continue to menu bar**. Music automation and system audio analysis start off by default. Turn them on here even if you granted macOS access in an earlier version. You can leave everything off and enable features later in **••• → Welcome & Permissions**.

Select **Always show battery % when idle** from the pill settings to keep the charge level visible on battery power. The default shows it only on external power.

## Using the pill

### Switch players

<img src="docs/cards.png" width="320" alt="Sample Safari stream with a selectable Music card behind it">

Pause Music while another app plays and the pill follows the active player.

When several apps play at once, a number on the artwork shows how many are active. Click the pill, then choose a card below the player to bring it forward. The selection stays put until that source pauses or stops. Tabs in the same browser share one card.

Apps that only expose audio output may show an app icon and name instead of track details. Output activity can include silent streams. When macOS cannot target the selected player, use **Open** to control it in the source app.

**YouTube in Safari** — Start a video with sound and allow a few seconds for detection. On macOS 14.2 and later, Dynamic Pill can associate WebKit audio with Safari even when the video title is missing. Look for **Safari** or **Audio output**. If the card is missing, check that the tab is playing audio and that you launched version 3.10.1. The optional equalizer permission is separate from player detection.

### Two-finger swipes

Hover over the pill and swipe right for the next track or left for the previous one. The pill expands to reveal the direction. Swipe up to raise system volume or down to lower it. In **Two-finger swipes**, enable or invert **Tracks** and **Volume** independently. Track changes require a controllable player.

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

Read [Permissions and local data](PRIVACY.md) before enabling integrations. See [the release notes](CHANGELOG.md) for the 3.10.1 feature overview and [development notes](CONTRIBUTING.md) for testing and packaging.
