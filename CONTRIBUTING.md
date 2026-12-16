# Development

Use Swift Package Manager from the root. The app lives in `Sources/NotchIsland`. The Swift Testing suite lives in `Tests/NotchIslandTests`. No third-party Swift packages are required.

Run `swift test` and `./scripts/build.sh` before submitting changes. To regenerate the activity strip, battery and stacked player previews from fixture data, run

```sh
CARDS_PREVIEW="$PWD/docs/cards.png" PILL_PREVIEW="$PWD/docs/activities.png" IDLE_PREVIEW="$PWD/docs/power.png" swift test
```

For UI changes, check hover, click, dismissal and crowded menu bar behavior with Reduce Motion both on and off. Test permission denial and recovery for any integration you change. Include your macOS version and steps to reproduce any bugs.

### Playback checks

On macOS 14.2 or newer, play an audible video in Safari with Music paused. Check for a Safari card, then resume Music and select each player. Verify that playback controls affect only the selected source or offer to open its app. Pause one player and check that the other stays visible. Test both swipe directions with each inversion setting and repeat with gestures disabled.

## Releases

Update both version keys in `Packaging/Info.plist` and add release notes. Test the built app on a Mac with a fresh permissions profile. Keep signing credentials and compiled apps out of Git. For public binary distribution, use Developer ID signing, hardened runtime with the required entitlements, notarization and stapling. The local build script does not perform those distribution steps.
