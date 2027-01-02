# Dynamic Pill — Repository Architecture

Dynamic Pill uses a single SwiftPM executable target (`Sources/NotchIsland/`) organized into a strict, domain-separated folder schema so **Notch**, **Menu-Bar Pill**, **Animations**, **Settings**, **Core**, and every **Feature** stay isolated and easy to scale without collisions.

## Top-Level Layout

```text
Sources/NotchIsland/
├── Core/             # App entry, shared state, panel shell, localization, platform infra
├── Notch/            # Physical-notch / floating-capsule shell ONLY (never Menu-Bar Pill)
├── MenuBarPill/      # Status-item Menu-Bar Pill shell ONLY (never Notch)
├── Animations/       # Every glow, liquid reveal, waveform, idle loop, artwork FX, & token
├── Settings/         # Settings window, theme, panes, NotchSettings vs PillSettings
├── Features/         # One dedicated folder per feature (controller + overlay together)
└── Resources/        # Localizable.xcstrings (kept here for Package.swift resource processing)

Tests/NotchIslandTests/
├── Core/             # Shared infra & registry tests
├── Animations/       # Liquid reveal physics, audio beat, global audio output tests
├── MenuBarPill/      # Menu-bar pill rendering & behavior tests
├── Features/         # Domain tests mirroring Sources/NotchIsland/Features/
└── Waves/            # Milestone & feature-wave integration test suites
```

## Subfolder Schema

### `Core/`
| Folder | Owns |
| --- | --- |
| `Core/App/` | `NotchIslandApp`, `ActivityModel`, `ActivityPanel`, `ToolsTabView`, `Welcome` |
| `Core/Localization/` | `LocalizationHelper` (`L10n`, `LocalizationSettings`) |
| `Core/Platform/` | `ProcessRunner`, `SystemPowerLifecycle`, `HapticFeedbackManager`, `UpdateManager` |
| `Core/Registry/` | `ModuleRegistry` (Command Palette & shared Quick Actions) |

### `Notch/` *(strictly separate from `MenuBarPill/`)*
| Folder | Owns |
| --- | --- |
| `Notch/Host/` | `NotchOverlayHost`, `HideNotchOverlay`, `DetachedTabHost` |
| `Notch/Display/` | `DisplayResolver`, `DeviceDisplayProfile` |
| `Notch/Notifications/` | `NotificationDropdownOverlay` |
| `Notch/AppsDock/` | `PinnedAppsSideDock` |
| `Notch/Input/` | `CommandPalette`, `KnockMonitor` |

### `MenuBarPill/` *(strictly separate from `Notch/`)*
| Folder | Owns |
| --- | --- |
| `MenuBarPill/Capsule/` | `ActivityPill`, `LiveIcons`, `MenuBarSpace`, `PanelReveal` |
| `MenuBarPill/Gestures/` | `PillHover`, `TrackSwipe` |
| `MenuBarPill/IconHiding/` | `MenuBarSeparatorController` (chevron + separator + auto-rehide) |

### `Animations/` *(dedicated subfolder per visual/light effect)*
| Folder | Owns |
| --- | --- |
| `Animations/Tokens/` | `NotchAnimationTokens`, `PremiumSurfaceTokens` (`PremiumPalette`, `ObsidianTitaniumSurface`, `ObsidianCardSurface`) |
| `Animations/LiquidReveal/` | `LiquidNotchReveal`, `LiquidRevealPhysics` |
| `Animations/Waveform/` | `UnderNotchWaveform`, `WaveformView`, `AudioBeatMonitor`, `GlobalAudioOutputMonitor` |
| `Animations/Idle/` | `IdleNotchAnimation` |
| `Animations/Artwork/` | `CoverFlip`, `ArtworkColorExtractor` |

### `Settings/` *(Notch Settings & Pill Settings separated)*
| Folder | Owns |
| --- | --- |
| `Settings/Window/` | `SettingsWindow` |
| `Settings/Theme/` | `SettingsDesignSystem` (`SettingsAppearance`, `CyberAuroraBackdrop`, `CyberGlassCard`) |
| `Settings/Panes/` | `SettingsFeaturePanes` |
| `Settings/NotchSettings/` | `WorkspacePreferences` (notch geometry, display mode, profiles, liquid reveal) |
| `Settings/PillSettings/` | `WorkspaceM3Settings` (utility/pill preferences) |

### `Features/` *(one dedicated folder per feature)*
- `Features/Media/` (+ `Lyrics/`)
- `Features/FileTray/` (drop shelf, AirDrop, quick convert)
- `Features/Clipboard/` (history + OCR + quick transforms)
- `Features/Capture/` (screen capture, screenshot watcher, color eyedropper)
- `Features/AudioAndDevices/` (output switcher, headphones, Galaxy Buds, peripherals, USB mounts)
- `Features/PowerAndHUD/` (battery, keep awake, volume/brightness/caps-lock HUD, system pulse)
- `Features/Meetings/` (live meeting studio, meeting survival, sensors, mic activity, camera mirror + overlay, camera guard, quiet hours)
- `Features/WindowSnap/` (snapper, drag-to-notch monitor, snap zone overlay)
- `Features/Productivity/` (`Clock/`, `Focus/`, `Scratchpad/`, `Teleprompter/`, `Calendar/`, `Reminders/`, `Shortcuts/`, `SnippetsAndLauncher/`)
- `Features/SystemUtilities/` (`CleaningLock/`, `KeystrokeHUD/`, `Terminal/`)
- `Features/Developer/` (`AIUsage/`, `LocalAPI/`)

## Placement Rules for Future Code
1. **New Notch shell behavior** → `Notch/<Subfolder>/` (never inside `MenuBarPill/`).
2. **New Menu-Bar Pill behavior** → `MenuBarPill/<Subfolder>/` (never inside `Notch/`).
3. **New light, glow, wave, transition, or surface token** → `Animations/<EffectSubfolder>/`.
4. **New Notch-only or Pill-only settings** → `Settings/NotchSettings/` or `Settings/PillSettings/`.
5. **New standalone feature** → create `Features/<Domain>/<FeatureName>/` keeping controller, overlay, and helpers together.
6. **New tests** → place under the matching folder in `Tests/NotchIslandTests/`.
7. **Resources** → keep localization catalogs in `Sources/NotchIsland/Resources/`.
