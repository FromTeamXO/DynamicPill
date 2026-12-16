# Development

Use Swift Package Manager from the root. The app lives in `Sources/NotchIsland`. The Swift Testing suite lives in `Tests/NotchIslandTests`. No third-party Swift packages are required.

Run `swift test` and `./scripts/build.sh` before submitting changes. To regenerate the two README images from fixture data, run

```sh
PILL_PREVIEW="$PWD/docs/activities.png" IDLE_PREVIEW="$PWD/docs/power.png" swift test
```

For UI changes, check hover, click, dismissal and crowded menu bar behavior with Reduce Motion both on and off. Test permission denial and recovery for any integration you change. Include your macOS version and steps to reproduce any bugs.

## Releases

Update both version keys in `Packaging/Info.plist` and add release notes. Test the built app on a Mac with a fresh permissions profile. Keep signing credentials and compiled apps out of Git. For public binary distribution, use Developer ID signing, hardened runtime with the required entitlements, notarization and stapling. The local build script does not perform those distribution steps.
