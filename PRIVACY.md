# Permissions and local data

Dynamic Pill 3.10.1 has no analytics service or account requirement. The following features interact with macOS and other apps.

| Feature | Access and purpose |
| --- | --- |
| Now Playing | Automation lets AppleScript read Apple Music metadata and control playback. MediaRemote and playback notifications supply information from compatible apps. On macOS 14.2 or later, the app also checks Core Audio output activity and matches player processes to running apps. For Safari, a private macOS function identifies the app responsible for a WebKit audio process. This fallback reads no audio samples or browser history. |
| Swipes | Horizontal gestures send track commands to the selected supported player. Vertical gestures change system output volume. Each gesture can be disabled separately. |
| Equalizer | A global Core Audio tap can receive system playback from **all apps**, including calls. It computes frequency levels in memory. It does not use the microphone or save audio files. Deny system audio access to use animated fallback bars. |
| Microphone and camera indicators | The app checks device and process activity. These indicators are estimates. Use macOS privacy indicators for confirmation. |
| Clock | The app reads the local mobiletimerd database and stopwatch preferences. Starting a timer passes minutes through a temporary text file to Shortcuts. Accessibility grants broad UI control and is used for Clock buttons when no matching shortcut is found. |
| AirDrop | The optional **Show incoming AirDrops** setting watches Downloads for new files and inspects transfer metadata. Sending files uses the system sharing service. |
| Battery | The app checks system power and CPU usage. CPU usage is an estimate of energy impact. Changing Energy Mode runs pmset for all power sources and may require administrator authorization. |

## Shortcut names

The first installed name in each row can run automatically when you press that control. Check that these shortcuts do what you expect.

| Control | Names in priority order |
| --- | --- |
| Start | Clock Minutes |
| Pause | Clock Pause, Pause Timer |
| Resume | Clock Resume, Resume Timer |
| Reset | Clock Reset, Cancel Timer, Stop Timer |

Review or revoke permissions in **System Settings → Privacy & Security**. Remove personal filenames, media titles and account details before posting diagnostics.
