# Development

Use Swift Package Manager from the root. The app lives in `Sources/NotchIsland`. The Swift Testing suite lives in `Tests/NotchIslandTests`. No third-party Swift packages are required.

Run `swift test` and `./scripts/build.sh` before submitting changes. To regenerate the activity strip, battery, welcome and stacked player previews from fixture data, run

```sh
WELCOME_PREVIEW="$PWD/docs/welcome.png" CARDS_PREVIEW="$PWD/docs/cards.png" PILL_PREVIEW="$PWD/docs/activities.png" IDLE_PREVIEW="$PWD/docs/power.png" swift test --no-parallel
```

For UI changes, check hover, click, dismissal and crowded menu bar behavior with Reduce Motion both on and off. Test permission denial and recovery for any integration you change. Include your macOS version and steps to reproduce any bugs.

### Playback checks

On macOS 14.2 or newer, play an audible video in Safari with Music paused. Check for a Safari card, then resume Music and select each player. Verify that playback controls affect only the selected source or offer to open its app. Pause one player and check that the other stays visible. Test both swipe directions with each inversion setting and repeat with gestures disabled.

Check vertical swipes over the cards separately from the menu bar volume gesture. Verify Safari’s window check and direct video controls independently. Confirm that selecting a different tab does not resume an unrelated video. Repeat a Music track, then try a second recording with the same title and different artwork.

Run the built app’s UI checks in a desktop session with other copies closed. The checks open temporary panels, simulate pointer transitions and exercise drag-and-drop with a sample file.

```sh
"dist/Dynamic Pill.app/Contents/MacOS/Dynamic Pill" --check-activities --check-popover
```

Look for `Status item and shared popover true`. Check that clicking during expansion reverses smoothly, that the top edge stays anchored and that the hover player expands into the full panel.

## Releases

Update both version keys in `Packaging/Info.plist` and add release notes. Test the built app on a Mac with a fresh permissions profile. Keep signing credentials and compiled apps out of Git. For public binary distribution, use Developer ID signing, hardened runtime with the required entitlements, notarization and stapling. The local build script does not perform those distribution steps.

Before tagging, compare the app version with the README links. Stage the app and an Applications symlink, create a compressed disk image and mount it read-only. Verify the bundled signature and architecture. Generate the checksum with `shasum -a 256` from the DMG directory so the file contains only the basename. Attach the DMG and its .sha256 file to the release, then verify a fresh download. Disclose signing and notarization status in the release notes.

## Source map

Within `Sources/NotchIsland`, start with the domain folder that owns the behavior you want to change. See [ARCHITECTURE.md](ARCHITECTURE.md) for the full schema and placement rules.

| Folder | Responsibilities |
| --- | --- |
| `Core/` | App entry, shared model, panel shell, localization, platform infra, module registry |
| `Notch/` | Physical-notch & floating-capsule shell, Live Glance hover card, notifications, apps dock, command palette, Knock |
| `MenuBarPill/` | Status-item Menu-Bar Pill shell, hover/swipe gestures, menu-bar icon hiding |
| `Animations/` | Animation tokens, liquid reveal, under-notch waveform, idle loop, artwork FX |
| `Settings/` | Settings window, design system, panes, Notch settings, Menu-Bar Pill settings, Utility settings |
| `Features/` | Self-contained feature folders (Media, FileTray, Clipboard, Capture, Meetings, PowerAndHUD, WindowSnap, Productivity, etc.) |
| `Resources/` | Localization catalogs (`Localizable.xcstrings`) |
