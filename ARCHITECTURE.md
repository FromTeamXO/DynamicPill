# Dynamic Pill — Repository Architecture

Dynamic Pill uses a single SwiftPM executable target (`Sources/NotchIsland/`) organized into strict **Shared / Notch / Pill** domain folders so **every feature and shared setting stays linked across both modes**, while **Notch-only** and **Menu-Bar Pill-only** UI, animations, and gestures stay isolated for fast navigation, safe scaling, and low AI token cost.

> **Current totals:** `Sources/NotchIsland/` has **142** `.swift` files (+ `Resources/Localizable.xcstrings`); `Tests/NotchIslandTests/` has **65** `.swift` files (**207** `.swift` files total, **0** empty directories, **0** `Waves/` directory).

## AI & Developer Fast Lookup

| Concern | Exact path |
| --- | --- |
| App launch, mode switch, host wiring | `Sources/NotchIsland/Core/App/NotchIslandApp.swift` |
| Shared host protocol (`ActivityHost`) | `Sources/NotchIsland/Core/App/ActivityHost.swift` |
| Shared state (`ActivityModel`, `ActivityTab`, `onDismissActiveHost`) | `Sources/NotchIsland/Core/App/ActivityModel.swift` |
| Detached tab window host | `Sources/NotchIsland/Core/App/DetachedTabHost.swift` |
| Expanded panel container & tab sections | `Sources/NotchIsland/Core/App/Panel/` |
| Tools tab launchpad & per-tool panes | `Sources/NotchIsland/Core/App/Tools/` |
| Shared floating tool overlay coordinator | `Sources/NotchIsland/Core/Platform/ToolOverlayCoordinator.swift` |
| Shared platform services (Tool overlays, Multi-Tap, Mini Settings, Command Palette, Knock, Display, Side Dock, Haptics, Power, Process, Updates) | `Sources/NotchIsland/Core/Platform/` |
| Localization (`L10n`, `LocalizationSettings`) | `Sources/NotchIsland/Core/Localization/LocalizationHelper.swift` |
| Module registry & quick actions | `Sources/NotchIsland/Core/Registry/ModuleRegistry.swift` |
| Notch capsule host, views, notifications & layout | `Sources/NotchIsland/Notch/Host/` |
| Notch hover Live Glance card | `Sources/NotchIsland/Notch/Glance/NotchLiveGlanceView.swift` |
| Notch display profiles | `Sources/NotchIsland/Notch/Display/DeviceDisplayProfile.swift` |
| Notch Play/Pause & alert dropdown card | `Sources/NotchIsland/Notch/Notifications/NotificationDropdownOverlay.swift` |
| Menu-Bar Pill host (`ActivityBar`, `FloatingActivityPanel`) | `Sources/NotchIsland/MenuBarPill/Host/` |
| Menu-Bar Pill capsule UI & spacing | `Sources/NotchIsland/MenuBarPill/Capsule/` |
| Menu-Bar Pill hover & swipe gestures | `Sources/NotchIsland/MenuBarPill/Gestures/` |
| Menu-bar icon hiding (`MenuBarSeparatorController`) | `Sources/NotchIsland/Features/SystemUtilities/MenuBarHide/MenuBarSeparatorController.swift` |
| Shared visual FX, palette, waveform & artwork anims | `Sources/NotchIsland/Animations/Shared/` |
| Notch-only animations & liquid timing tokens | `Sources/NotchIsland/Animations/Notch/` |
| Menu-Bar Pill-only popover reveal curve | `Sources/NotchIsland/Animations/Pill/PanelReveal.swift` |
| Settings window, design system & `WorkspacePreferences` core | `Sources/NotchIsland/Settings/Shared/` |
| Settings pane views & utility cards | `Sources/NotchIsland/Settings/Shared/Panes/` |
| Notch-only settings pane, card & `WorkspacePreferences+Notch` | `Sources/NotchIsland/Settings/Notch/` |
| Pill-only settings card (`PILL ONLY` badge) | `Sources/NotchIsland/Settings/Pill/PillSettingsCard.swift` |
| Utility monitoring toggles (`WorkspaceM3Settings`) | `Sources/NotchIsland/Settings/Utilities/WorkspaceM3Settings.swift` |
| Play/Pause transition detector | `Sources/NotchIsland/Features/Media/PlaybackTransitionDetector.swift` |
| Teleprompter controller & floating overlay | `Sources/NotchIsland/Features/Productivity/Teleprompter/` |
| Any other feature controller / overlay | `Sources/NotchIsland/Features/<Domain>/<Feature>/` |
| Localization string catalog | `Sources/NotchIsland/Resources/Localizable.xcstrings` |
| Shared test helpers (`makeTestDefaults`, temp dirs, repo root) | `Tests/NotchIslandTests/TestSupport/TestDefaults.swift` |

## Top-Level Layout

```text
Sources/NotchIsland/                # 142 .swift files + 1 resource catalog
├── Core/                           # 35 files — App (22), Localization (1), Platform (11), Registry (1)
├── Notch/                          #  8 files — Host (5), Glance (1), Display (1), Notifications (1)
├── MenuBarPill/                    #  7 files — Host (2), Capsule (3), Gestures (2)
├── Animations/                     # 12 files — Shared (6), Notch (5), Pill (1)
├── Settings/                       # 22 files — Shared (17 incl. Panes/ & Utilities/), Notch (3), Pill (1), Utilities (1)
├── Features/                       # 58 files — Self-contained features shared by BOTH Notch & Pill
└── Resources/                      # Localizable.xcstrings

Tests/NotchIslandTests/             # 65 .swift files (1:1 mirrored; zero Waves/)
├── Core/                           # 10 files — Localization (2), Platform (7), Registry (1)
├── Notch/                          #  2 files — Glance (1), Host (1)
├── MenuBarPill/                    #  1 file  — ActivityTests.swift
├── Animations/                     #  6 files — Shared (3), Notch (3)
├── Settings/                       #  3 files — Shared (2), Utilities (1)
├── Features/                       # 42 files — Mirrors Sources/NotchIsland/Features/
└── TestSupport/                    #  1 file  — TestDefaults.swift
```

## Subfolder Schema

### `Core/` (35 `.swift` files)

| Folder | Files | Owns |
| --- | :---: | --- |
| `Core/App/` | 5 | `NotchIslandApp`, `ActivityHost`, `ActivityModel`, `DetachedTabHost`, `Welcome` |
| `Core/App/Panel/` | 8 | `ActivityPanel`, `PanelSharedComponents`, `UpdateBannerSection`, `BatteryControlSection`, `PlayerSection`, `FileTraySection`, `ClockSection`, `DetachedTabContent` |
| `Core/App/Tools/` | 9 | `ToolsTabView`, `ToolsSharedComponents`, `ToolsFocusAndNotesPanes`, `ToolsPrompterAndRemindersPanes`, `ToolsCaptureAndSnapPanes`, `ToolsMeetingsPanes`, `ToolsSystemPanes`, `ToolsDeveloperPanes`, `ToolsShellPanes` |
| `Core/Localization/` | 1 | `LocalizationHelper` (`L10n`, `LocalizationSettings`) |
| `Core/Platform/` | 11 | `ToolOverlayCoordinator`, `MultiTapController`, `MiniSettingsOverlay`, `CommandPalette`, `DisplayResolver`, `HapticFeedbackManager`, `KnockMonitor`, `PinnedAppsSideDock`, `ProcessRunner`, `SystemPowerLifecycle`, `UpdateManager` |
| `Core/Registry/` | 1 | `ModuleRegistry` (Command Palette & shared Quick Actions) |

### `Notch/` (8 `.swift` files — strictly separate from `MenuBarPill/`)

| Folder | Files | Owns |
| --- | :---: | --- |
| `Notch/Host/` | 5 | `NotchOverlayHost`, `NotchHostViews`, `NotchOverlayHost+Layout`, `NotchOverlayHost+Notifications`, `HideNotchOverlay` |
| `Notch/Glance/` | 1 | `NotchLiveGlanceView` (also contains `LiveGlancePrimary`, `LiveGlanceChipItem`, `LiveGlanceSummary`, `NotchLiveGlanceLayout`, `PlaybackDisplayFormatter`, `PlatformTileCache`) |
| `Notch/Display/` | 1 | `DeviceDisplayProfile` |
| `Notch/Notifications/` | 1 | `NotificationDropdownOverlay` |

### `MenuBarPill/` (7 `.swift` files — strictly separate from `Notch/`)

| Folder | Files | Owns |
| --- | :---: | --- |
| `MenuBarPill/Host/` | 2 | `ActivityBar`, `FloatingActivityPanel` (`PillImage`, `FileReceiver`, `ActivityPopoverPanel`, `FloatingActivityPanel`) |
| `MenuBarPill/Capsule/` | 3 | `ActivityPill`, `LiveIcons`, `MenuBarSpace` |
| `MenuBarPill/Gestures/` | 2 | `PillHover`, `TrackSwipe` |

> **Shared boundary note:** `ActivityPanel` reuses `TrackSwipeRegion` (`MenuBarPill/Gestures/TrackSwipe.swift`) and `TransferMark` (`MenuBarPill/Capsule/LiveIcons.swift`), and `AirDropController` publishes `AirDropStatus` (`LiveIcons.swift`). Keep those types cohesive where they live unless full zero-import shell isolation is requested.

### `Animations/` (12 `.swift` files)

| Folder | Files | Owns |
| --- | :---: | --- |
| `Animations/Shared/` | 6 | `ArtworkColorExtractor`, `AudioBeatMonitor`, `CoverFlip`, `GlobalAudioOutputMonitor`, `PremiumSurfaceTokens`, `WaveformView` |
| `Animations/Notch/` | 5 | `IdleNotchAnimation`, `LiquidNotchReveal`, `LiquidRevealPhysics`, `NotchAnimationTokens`, `UnderNotchWaveform` |
| `Animations/Pill/` | 1 | `PanelReveal` |

### `Settings/` (22 `.swift` files)

| Folder | Files | Owns |
| --- | :---: | --- |
| `Settings/Shared/` | 4 | `SettingsWindow`, `SettingsDesignSystem`, `WorkspacePreferences`, `WorkspacePreferencesTypes` |
| `Settings/Shared/Panes/` | 9 | `SettingsWelcomePane`, `SettingsGeneralPane`, `SettingsModulesPane`, `SettingsControlsPane`, `MultiTapSettingsCard`, `SettingsPowerAudioPane`, `SettingsActionsPane`, `SettingsAboutPane`, `SettingsUtilitiesPane` |
| `Settings/Shared/Panes/Utilities/` | 4 | `UtilitiesProductivityCards`, `UtilitiesWindowAndCaptureCards`, `UtilitiesDeveloperCards`, `UtilitiesSystemCards` |
| `Settings/Notch/` | 3 | `SettingsNotchPane`, `NotchSettingsCard` (`NotchWaveAndAlertsCard`), `WorkspacePreferences+Notch` |
| `Settings/Pill/` | 1 | `PillSettingsCard` (`PillCompactAppearanceCard`, `PillSwipeSettingsCard` — embedded from `SettingsGeneralPane` & `SettingsControlsPane`) |
| `Settings/Utilities/` | 1 | `WorkspaceM3Settings` (clipboard/screenshot/download/USB/meeting monitor toggles) |

### `Features/` (58 `.swift` files — shared across BOTH Notch & Pill)

| Folder | Files | Owns |
| --- | :---: | --- |
| `Features/AudioAndDevices/` | 5 | `AudioOutputSwitcher`, `GalaxyBuds`, `HeadphoneMonitor`, `PeripheralBatteryMonitor`, `VolumeMountMonitor` |
| `Features/Capture/` | 3 | `ColorEyedropper`, `ScreenCaptureController`, `ScreenshotWatcher` |
| `Features/Clipboard/` | 2 | `ClipboardHistoryManager`, `ClipboardTransforms` |
| `Features/Developer/AIUsage/` | 1 | `AIUsageTracker` |
| `Features/Developer/LocalAPI/` | 1 | `LocalDeveloperAPI` |
| `Features/FileTray/` | 4 | `AirDropController`, `AirDropReceipts`, `DropTrayManager`, `FileQuickConvert` |
| `Features/Media/` | 9 | `LocalMusicArtwork`, `MediaPlatformTheme`, `MediaRemoteController`, `MusicCovers`, `MusicSnapshot`, `PlaybackDeck`, `PlaybackTransitionDetector`, `PlayerCommand`, `SpotifySnapshot` |
| `Features/Media/Lyrics/` | 2 | `LyricsPanel`, `LyricsService` |
| `Features/Meetings/` | 8 | `CameraGuardController`, `CameraMirrorController`, `CameraMirrorOverlay`, `FocusQuietHoursController`, `LiveMeetingStudioController`, `MeetingSurvivalController`, `MicrophoneActivity`, `SensorActivityMonitor` |
| `Features/PowerAndHUD/` | 5 | `BatteryMonitor`, `KeepAwakeController`, `SystemHUDMonitor`, `SystemPulseController`, `SystemStatsSnapshot` |
| `Features/Productivity/Calendar/` | 1 | `CalendarUpcomingController` |
| `Features/Productivity/Clock/` | 2 | `ClockActivity`, `ClockCommand` |
| `Features/Productivity/Focus/` | 1 | `FocusTimerController` |
| `Features/Productivity/Reminders/` | 1 | `RemindersController` |
| `Features/Productivity/Scratchpad/` | 1 | `ScratchpadStore` |
| `Features/Productivity/Shortcuts/` | 1 | `ShortcutsRunner` |
| `Features/Productivity/SnippetsAndLauncher/` | 1 | `SnippetsAndLauncher` |
| `Features/Productivity/Teleprompter/` | 2 | `TeleprompterController`, `TeleprompterOverlay` |
| `Features/SystemUtilities/CleaningLock/` | 1 | `KeyboardCleaningLock` |
| `Features/SystemUtilities/KeystrokeHUD/` | 2 | `KeystrokeHUDController`, `KeystrokeHUDOverlay` |
| `Features/SystemUtilities/MenuBarHide/` | 1 | `MenuBarSeparatorController` |
| `Features/SystemUtilities/Terminal/` | 1 | `NotchTerminalController` |
| `Features/WindowSnap/` | 3 | `WindowDragSnapMonitor`, `WindowSnapZoneOverlay`, `WindowSnapper` |

### `Resources/` (1 file)

- `Sources/NotchIsland/Resources/Localizable.xcstrings`

### `Tests/NotchIslandTests/` (64 `.swift` files — 1:1 mirrored, zero `Waves/`)

| Folder | Files | Mirrors / Contents |
| --- | :---: | --- |
| `TestSupport/` | 1 | `TestDefaults.swift` (`makeTestDefaults`, `makeTempDirectory`, `posixPermissions`, `repoRootURL(from:)`) |
| `Core/Localization/` | 2 | `LocalizationCatalogTests`, `LocalizationHelperTests` |
| `Core/Platform/` | 6 | `DisplayResolverTests`, `HapticFeedbackManagerTests`, `KnockDetectorTests`, `PowerLifecycleTests`, `ProcessRunnerTests`, `UpdateManagerTests` |
| `Core/Registry/` | 1 | `ModuleRegistryTests` |
| `Notch/Glance/` | 1 | `LiveGlanceTests` |
| `Notch/Host/` | 1 | `HideNotchOverlayTests` |
| `MenuBarPill/` | 1 | `ActivityTests` *(shared legacy suite; add new Pill tests under `MenuBarPill/{Host,Capsule,Gestures}/`)* |
| `Animations/Notch/` | 3 | `IdleNotchAnimationTests`, `LiquidRevealTests`, `NotchAnimationTokensTests` |
| `Animations/Shared/` | 3 | `AudioBeatTests`, `GlobalAudioOutputTests`, `PremiumPaletteTests` |
| `Settings/Shared/` | 2 | `SettingsThemeStoreTests`, `WorkspacePreferencesTests` |
| `Settings/Utilities/` | 1 | `WorkspaceM3SettingsTests` |
| `Features/AudioAndDevices/` | 4 | `AudioOutputSwitcherTests`, `BudsTests`, `HeadphoneTests`, `PeripheralBatteryMonitorTests` |
| `Features/Capture/` | 2 | `ColorEyedropperTests`, `ScreenCaptureControllerTests` |
| `Features/Clipboard/` | 2 | `ClipboardHistoryManagerTests`, `ClipboardTransformsTests` |
| `Features/Developer/AIUsage/` | 1 | `AIUsageTrackerTests` |
| `Features/Developer/LocalAPI/` | 1 | `LocalDeveloperAPITests` |
| `Features/FileTray/` | 3 | `AirDropReceiptsTests`, `DropTraySecurityTests`, `FileQuickConvertTests` |
| `Features/Media/` | 6 | `LocalMusicArtworkTests`, `MediaThemeTests`, `PlaybackTests`, `PlaybackTransitionTests`, `SpotifyTests`, `WhatsAppMediaDetectionTests` |
| `Features/Media/Lyrics/` | 1 | `LyricsTests` |
| `Features/Meetings/` | 5 | `CameraGuardControllerTests`, `CameraMirrorControllerTests`, `FocusQuietHoursControllerTests`, `LiveMeetingStudioControllerTests`, `MicrophoneActivityTests` |
| `Features/PowerAndHUD/` | 3 | `KeepAwakeControllerTests`, `SystemHUDInterceptorTests`, `SystemPulseControllerTests` |
| `Features/Productivity/Calendar/` | 1 | `CalendarUpcomingControllerTests` |
| `Features/Productivity/Clock/` | 1 | `ClockHardeningTests` |
| `Features/Productivity/Focus/` | 1 | `FocusTimerControllerTests` |
| `Features/Productivity/Reminders/` | 1 | `RemindersControllerTests` |
| `Features/Productivity/Scratchpad/` | 1 | `ScratchpadStoreTests` |
| `Features/Productivity/Shortcuts/` | 1 | `ShortcutsRunnerTests` |
| `Features/Productivity/SnippetsAndLauncher/` | 1 | `SnippetsAndLauncherStoreTests` |
| `Features/Productivity/Teleprompter/` | 1 | `TeleprompterControllerTests` |
| `Features/SystemUtilities/CleaningLock/` | 1 | `KeyboardCleaningLockTests` |
| `Features/SystemUtilities/KeystrokeHUD/` | 1 | `KeystrokeHUDControllerTests` |
| `Features/SystemUtilities/MenuBarHide/` | 1 | `MenuBarSeparatorControllerTests` |
| `Features/SystemUtilities/Terminal/` | 1 | `NotchTerminalControllerTests` |
| `Features/WindowSnap/` | 2 | `WindowDragSnapMonitorTests`, `WindowSnapperTests` |

## Placement Rules for Future Contributors & AI Agents

1. **Shared host/platform infrastructure** → `Core/App/` (`ActivityHost`, `ActivityModel`, `DetachedTabHost`, `Panel/`, `Tools/`) or `Core/Platform/` (`ToolOverlayCoordinator`, `CommandPalette`, `DisplayResolver`, `KnockMonitor`, `PinnedAppsSideDock`, system utilities). Never bury shared types inside `Notch/` or `MenuBarPill/`.
2. **Notch-only vs Pill-only shell UI** → `Notch/{Host,Glance,Display,Notifications}/` vs `MenuBarPill/{Host,Capsule,Gestures}/`. Keep the two shells decoupled; both conform to `ActivityHost`.
3. **Notch-only vs Pill-only animations** → `Animations/Notch/` vs `Animations/Pill/`; shared FX, palette, waveform, and audio monitors → `Animations/Shared/`.
4. **Settings placement & key stability** → Shared window/design system/preferences go in `Settings/Shared/`, panes in `Settings/Shared/Panes/` (utility cards in `Settings/Shared/Panes/Utilities/`), Notch-only pane/card/extension in `Settings/Notch/`, Pill-only card in `Settings/Pill/`, and utility monitors in `Settings/Utilities/`. Never rename existing `UserDefaults` key strings when moving or splitting properties.
5. **New standalone feature** → `Features/<Domain>/<FeatureName>/` with its controller and overlay together. Keep features independent of `Notch/` and `MenuBarPill/` host types; wire overlays through `Core/Platform/ToolOverlayCoordinator.swift` and `ActivityModel.onDismissActiveHost`.
6. **Floating tool overlay z-order** → Both host panels (`ActivityPopoverPanel`, `NotchExpandedPanel`), `DetachedTabHost`, and `PinnedAppsSideDock` sit at `NSWindow.Level.popUpMenu` (`101`). Keep floating tool overlays strictly above `.popUpMenu`:
   - `TeleprompterOverlay`, `CameraMirrorOverlay`: `.popUpMenu + 2` (`103`)
   - `KeystrokeHUDOverlay`: `.popUpMenu + 3` (`104`)
   - `WindowSnapZoneOverlay`, `KeyboardCleaningLock`: `.popUpMenu + 4` (`105`)
   - Dismiss the active host on overlay launch via `onDismissActiveHost` / `ToolOverlayCoordinator`.
7. **New tests** → Mirror the exact `Sources/NotchIsland/` subfolder path under `Tests/NotchIslandTests/` (do **not** recreate `Waves/`). Reuse helpers from `TestSupport/TestDefaults.swift` instead of duplicating temp-dir, `UserDefaults`, or `#filePath` repo-root helpers.
8. **Resources & target hygiene** → Keep localization catalogs in `Sources/NotchIsland/Resources/`, remove empty directories after moves, and avoid adding new SwiftPM targets unless truly required (`Package.swift` points directly at `Sources/NotchIsland/`).
