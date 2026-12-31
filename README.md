# R-FocusTimer

**English** | [简体中文](README.zh-CN.md)

R-FocusTimer is a focus timer for iPhone and Mac: 25 minutes of focus, 5 minutes of rest, or any lengths you choose. It is for people who want a timer that lives in the system (Lock Screen, Control Center, menu bar, Siri) and keeps its data on the device.

![The 3D gimbal and the ring timer on iPhone, yearly statistics on Mac](docs/images/screenshot.png)

![The 3D gimbal in a wide window on Mac](docs/images/mac.png)

## Features

**Timer**

- Based on end times, so a session is still recorded if the app was closed or in the background when it finished
- Five built-in presets (25+5 by default), plus custom presets, down to one second per phase, that you can edit, delete and reorder
- Two timer faces: a progress ring (default), or a 3D gimbal whose beads and teeth mark the seconds, minutes and daily rounds
- Optional auto-loop that starts the next phase for you, stopping after 4 rounds without interaction (short rounds keep going until 10 minutes have passed)
- Ten completion sounds, using the same audio file for notifications and in-app playback

**iPhone**

- End-of-phase alerts as normal notifications, or as AlarmKit alarms with a button that starts the next phase
- Live Activity on the Lock Screen and in the Dynamic Island, with a small layout for the Apple Watch Smart Stack
- Home Screen widgets (small, medium), Lock Screen widgets, and a Control Center start/pause control
- Haptic feedback

**Mac**

- Menu bar item with the remaining time and a control panel
- Keyboard: Space to start or pause, ⌘R to reset, ⌘→ to skip, ⌘, for settings

**Both**

- Siri and Shortcuts actions: start, pause, resume, skip, reset
- A Focus filter that switches to a chosen preset when a system Focus turns on
- Statistics for today, the last 7 days, a monthly heat map and a yearly chart: completed sessions, focus time, interruptions and streaks
- Light, dark or system appearance

## Requirements

- iOS 27.0 or later, or macOS 27.0 or later (iPhone and Mac only; there is no iPad or Apple Watch app)
- Xcode 27 or later to build
- The interface and the Siri phrases are in English and Simplified Chinese, and follow the system language (any other language falls back to English)

## Build from source

There is no prebuilt download.

```bash
git clone https://github.com/Renato-GH/r-focus-timer.git
cd r-focus-timer
```

Check that it compiles, without signing:

```bash
# macOS
xcodebuild -project FocusTimer.xcodeproj -scheme FocusTimer \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO build

# iOS Simulator
xcodebuild -project FocusTimer.xcodeproj -scheme FocusTimer \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

To run it on your own devices:

1. Create `Local.xcconfig` next to `Config.xcconfig` with your own team and bundle ID. Git ignores this file. The widget extension's ID and the App Group are built from the bundle ID.

   ```
   DEVELOPMENT_TEAM = YOUR_TEAM_ID
   APP_BUNDLE_ID = com.yourname.FocusTimer
   ```

2. Open `FocusTimer.xcodeproj` in Xcode, select the `FocusTimer` scheme and run. The unit tests run on the Mac destination.

With a free Apple account, the iPhone app stops opening after 7 days and has to be installed again. `scripts/deploy_ios.sh` builds and reinstalls it from the command line:

```bash
IOS_DEVICE_UDID='<your device UDID>' ./scripts/deploy_ios.sh
```

AlarmKit permission is denied automatically in the Simulator, so alarms can only be tested on a real iPhone.

## API keys and costs

None. R-FocusTimer does not use any online service.

## Data

- The app has no networking code, account, analytics or ads.
- Focus records and presets are stored on the device with SwiftData. Settings and the current timer state are stored in UserDefaults (on iPhone, the timer state is in the App Group so the widgets can read it).
- You can delete all focus records in Settings.

## Known limitations

- No iCloud sync: iPhone and Mac keep separate data.
- Auto-loop is not available with AlarmKit alarms; you start the next phase from the alarm.
- With notifications turned off in the app, the Lock Screen card does not move to the next auto-loop phase until you open the app.
- After an automatic phase change, the Lock Screen sometimes shows the finished card before the new one.
- Focus phases shorter than one minute are not recorded in the statistics.
- iPhone alerts are scheduled up to 56 phases ahead. With auto-loop and very short phases they run out if the app stays in the background (4+6 seconds: after about four and a half minutes) and resume when you open it. The Lock Screen card and widgets can't keep up with phases of a few seconds.
- The 3D gimbal uses 200–300 MB of memory and more power than the ring. The memory is released when the app quits, not when you switch back to the ring.

## Maintenance

This is a personal project, shared as is. I may not reply to issues or keep updating it.

## License

[MIT](LICENSE). R-FocusTimer has no third-party code dependencies; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for the bundled assets.
