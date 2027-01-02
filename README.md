<div align="center">

<img src="docs/assets/hero-notch-3d.svg" width="100%" alt="Dynamic Pill — Obsidian Titanium 3D Notch Interface" />

<br />

<p>
  <a href="https://github.com/FromTeamXO/DynamicPill/releases/download/v3.17.0/Dynamic-Pill-3.17.0-arm64.dmg">
    <img src="https://img.shields.io/badge/DOWNLOAD-DMG_v3.17.0-0D111A?style=for-the-badge&logo=apple&logoColor=E8ECF4&labelColor=05070B" alt="Download Dynamic Pill v3.17.0 DMG" />
  </a>
  <img src="https://img.shields.io/badge/MACOS-14%2B_APPLE_SILICON-0D111A?style=for-the-badge&labelColor=05070B" alt="macOS 14+ Apple Silicon" />
  <img src="https://img.shields.io/badge/LICENSE-MIT-0D111A?style=for-the-badge&labelColor=05070B" alt="MIT License" />
  <img src="https://img.shields.io/badge/SWIFTUI-LOCAL--FIRST-0D111A?style=for-the-badge&labelColor=05070B" alt="SwiftUI Local-First" />
</p>

**A precision-crafted macOS Notch & Menu Bar workspace engineered in pure Obsidian Titanium SwiftUI.**<br />
<sub>Zero analytics · Zero accounts · 0% idle overlay CPU · Runs identically in Notch and Menu Bar Pill modes</sub>

<br />

[Download](https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.17.0) ·
[Plans](#free-vs-pro) ·
[Controls & Multi-Tap](#precision-controls--15-multi-tap) ·
[Architecture](#architecture) ·
[Screenshots](#visual-showcase) ·
[Build](#build-from-source) ·
[Privacy](PRIVACY.md) ·
[Security](SECURITY.md)

</div>

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Why Dynamic Pill

Dynamic Pill turns the MacBook notch (or top-center floating capsule on non-notched displays) and the macOS menu bar into one calm, responsive command surface.

- **Two-tier Notch interaction:** Hover over the notch for a **Live Glance** card (only active media, timer, meeting, or transfer — zero chrome, zero focus steal). Tap once to morph smoothly along a unified Liquid Glass curve into the full workspace.
- **Play / Pause alerts without track spam:** Automatic song changes stay quiet by default, while pressing Play/Pause on AirPods, Bluetooth earphones, or media keys drops an Obsidian artwork card with track, platform, and elapsed/total time.
- **Smart camera-axis placement:** Even when using **Menu Bar Pill** mode, camera-level tools (**Teleprompter**, **Camera Mirror**, and the **Window Snap** top strip) automatically open centered beneath the MacBook camera/notch instead of awkwardly under the menu-bar icon.
- **Obsidian Titanium craft:** Calm monochrome-pearl and muted-ice surfaces designed for Apple silicon with Reduce Motion support and hardened-runtime local builds.

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Free vs Pro

| Capability | Free Plan | Pro Plan *(Coming Soon)* |
| :--- | :---: | :---: |
| Notch Overlay, Floating Capsule & Menu Bar Pill modes | **Included** | Included |
| Hover Live Glance → Tap Full Workspace morph | **Included** | Included |
| **1–5 Custom Multi-Tap Actions** *(1 = Island, 2 = Mini Settings, 3–5 = any tool)* | **Included** | Included |
| Camera Mirror, Teleprompter (play/pause, speed, font, scroll, drag, stealth) | **Included** | Included |
| Apple Music, Spotify, Browser Media Themes, Synced Lyrics & CoreAudio Wave | **Included** | Included |
| Persistent File Shelf, AirDrop, Searchable Clipboard + Vision OCR, Snippets | **Included** | Included |
| Window Snap, Screen Capture, Color Eyedropper, Keystroke HUD, Terminal, Cleaning Lock | **Included** | Included |
| Volume / Brightness HUD replacement (opt-in), Keep Awake, Focus Timer, Notes, Reminders | **Included** | Included |
| **Teleprompter AI Integration** *(script drafting, tone polish & voice-cue pacing)* | — | **Planned** |

> [!NOTE]
> The core workspace, including customizable **1–5 Multi-Tap** gestures, **Mini Settings**, **Camera Mirror**, and the full manual **Teleprompter**, is free under the [MIT License](LICENSE). **Teleprompter AI Integration** is reserved for the upcoming Pro plan.

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Precision Controls & 1–5 Multi-Tap

Map any sequence of consecutive taps on the Notch capsule or Menu Bar Pill inside **Settings → Controls → Multi-Tap Actions**:

| Gesture | Default | Customizable To |
| :--- | :--- | :--- |
| **1 Tap** | Open Island / Workspace | Any action (zero wait when highest mapped tap) |
| **2 Taps** | **Mini Settings** *(compact quick-toggle card)* | Camera Mirror, Teleprompter, Mic Mute, File Tray, etc. |
| **3 Taps** | Off *(assignable)* | Custom feature of your choice |
| **4 Taps** | Off *(assignable)* | Custom feature of your choice |
| **5 Taps** | Off *(assignable)* | Custom feature of your choice |
| **⌃⌥K** | Command Palette | Configurable shortcut |
| **Knock** | Double-tap modifier key | Optional hands-free toggle |
| **2-Finger Swipes** | Track skip & Volume *(Pill Only)* | Independent enable & invert switches |

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Architecture

Every feature and shared preference is linked across both **Notch** and **Menu Bar Pill** modes via `ToolOverlayCoordinator`, while host shells, animations, and settings remain cleanly isolated under `Shared / Notch / Pill` folders.

<p align="center">
  <img src="docs/assets/architecture-hud.svg" width="100%" alt="Dynamic Pill Shared / Notch / Pill Architecture" />
</p>

```text
Sources/NotchIsland/
├── Core/             # App entry, ActivityModel, ActivityHost, ToolOverlayCoordinator, Panel/, Tools/
├── Notch/            # NotchOverlayHost, Glance/, Display/, Notifications/
├── MenuBarPill/      # ActivityBar, FloatingActivityPanel, Capsule/, Gestures/
├── Animations/       # Shared/ · Notch/ · Pill/
├── Settings/         # Shared/ (+ Panes/) · Notch/ · Pill/ · Utilities/
├── Features/         # Self-contained modules shared across both modes
└── Resources/        # Localizable.xcstrings (12 live locales)
```

Full directory map and placement rules live in [ARCHITECTURE.md](ARCHITECTURE.md).

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Visual Showcase

### Interactive Gestures

<table>
  <tr>
    <th align="center">Hover Glance</th>
    <th align="center">Switch Players</th>
    <th align="center">Synced Lyrics</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/hover.gif" width="260" alt="Hover preview animation" /></td>
    <td align="center"><img src="docs/cards.gif" width="260" alt="Switch players animation" /></td>
    <td align="center"><img src="docs/lyrics.gif" width="260" alt="Synced lyrics animation" /></td>
  </tr>
  <tr>
    <th align="center">AirDrop Drop Shelf</th>
    <th align="center">Track Swipe</th>
    <th align="center">Volume Swipe</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/airdrop.gif" width="260" alt="Drag to shelf for AirDrop" /></td>
    <td align="center"><img src="docs/track-swipe.gif" width="260" alt="Horizontal track swipe" /></td>
    <td align="center"><img src="docs/volume-swipe.gif" width="260" alt="Vertical volume swipe" /></td>
  </tr>
</table>

### Workspace Screens

<table>
  <tr>
    <td align="center"><img src="docs/v3.15/notch.png" width="420" alt="Notch & Liquid Settings" /><br /><sub>Notch &amp; Liquid Calibration</sub></td>
    <td align="center"><img src="docs/v3.15/now-playing.png" width="420" alt="Now Playing" /><br /><sub>Now Playing &amp; Synced Lyrics</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/v3.15/file-tray.png" width="420" alt="File Tray" /><br /><sub>Persistent File Shelf</sub></td>
    <td align="center"><img src="docs/v3.15/utilities.png" width="420" alt="Utilities" /><br /><sub>Clipboard OCR, Tools &amp; Snippets</sub></td>
  </tr>
</table>

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Install & Build

### Prebuilt Release (`macOS 14+ · Apple Silicon`)
1. Download [`Dynamic-Pill-3.17.0-arm64.dmg`](https://github.com/FromTeamXO/DynamicPill/releases/download/v3.17.0/Dynamic-Pill-3.17.0-arm64.dmg) and verify its SHA-256 from the [release page](https://github.com/FromTeamXO/DynamicPill/releases/tag/v3.17.0).
2. Drag **Dynamic Pill.app** into **Applications**.
3. On ad-hoc signed releases, right-click **Dynamic Pill.app → Open** on first launch (or allow it under **System Settings → Privacy & Security**).

### Build from Source

```sh
git clone https://github.com/FromTeamXO/DynamicPill.git
cd DynamicPill
swift test
./scripts/build.sh
open "dist/Dynamic Pill.app"
```

- Requires **Xcode / Swift toolchain** on macOS 14+ (zero third-party Swift packages).
- See [CONTRIBUTING.md](CONTRIBUTING.md) for UI checks (`--check-activities --check-popover`) and release packaging.

<p align="center"><img src="docs/assets/divider-hud.svg" width="100%" alt="" /></p>

## Trust, Privacy & Community

| Document | Purpose |
| :--- | :--- |
| [ARCHITECTURE.md](ARCHITECTURE.md) | `Shared / Notch / Pill` layout & fast lookup index |
| [PRIVACY.md](PRIVACY.md) | Complete list of macOS permissions & local caches |
| [SECURITY.md](SECURITY.md) | Private vulnerability reporting & supported versions |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Build, testing, and PR guidelines |
| [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) | Community standards (Contributor Covenant v2.1) |
| [SUPPORT.md](SUPPORT.md) | Troubleshooting & issue links |
| [LICENSE](LICENSE) | MIT License |

<div align="center">
  <br />
  <sub>Engineered locally for Apple silicon · Dynamic Pill · MIT Licensed</sub>
</div>
