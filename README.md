# ClickKit

Two-finger right click, three-finger middle click, Dock quit, and Finder close-all for macOS.

macOS 14 or later. Magic Mouse and/or trackpad. GPL-3.0 licensed.

<div align="center">

<br>

<img src="assets/icon.png" alt="" width="128" height="128" />

<h2>ClickKit</h2>

Tiny menu bar gestures for Magic Mouse and trackpad.

**[Download ClickKit.dmg](https://github.com/yashwanth941v/clickkit/releases/latest/download/ClickKit.dmg)**

</div>

## Install

### With an agent (recommended)

Copy this prompt to your agent:

> Install ClickKit from https://github.com/yashwanth941v/clickkit on this Mac by following `AGENTS.md`. Prefer the prebuilt DMG from the latest GitHub release; if you need to build from source and Xcode Command Line Tools are missing, ask me before installing them. Handle the setup, tell me when to grant Accessibility, and explain any Open Anyway prompt from macOS so I can approve it. Verify everything and walk me through the final smoke test.

### Manual

1. [Download ClickKit.dmg](https://github.com/yashwanth941v/clickkit/releases/latest/download/ClickKit.dmg).
2. Open the DMG and drag ClickKit to Applications.
3. Open ClickKit and grant Accessibility permission in System Settings:
   - **macOS 26/27:** Privacy & Security > System & App Protection Override
   - **macOS 14/15:** Privacy & Security > Accessibility

ClickKit is not notarized yet. It is built from this public source repo, so macOS only warns that it cannot verify the developer. Move it to Applications first, open it, click Done, then click Open Anyway in System Settings > Privacy & Security.

### From source

Requires Xcode Command Line Tools (`xcode-select --install`) and `git`.

```sh
git clone https://github.com/yashwanth941v/clickkit.git
cd clickkit
./install.sh
```

Then grant Accessibility permission as above and run `./verify.sh` to confirm setup. `./uninstall.sh` removes the app, preferences, status file, login item, and Accessibility entry.

## Gestures

| Device | Fingers | Action |
| --- | --- | --- |
| Magic Mouse | 1 | Left click (native) |
| Magic Mouse | 2 | Right click |
| Magic Mouse / trackpad | 3 | Middle click |
| Trackpad | 2 | Stays native (System Settings) |
| Trackpad | 3-finger tap | Middle click when macOS Tap to click is on, otherwise nothing |
| Magic Mouse | 3-finger tap | Nothing; only clicking acts |

- **Trackpad three-finger tap:** follows System Settings > Trackpad > Tap to click automatically, with no separate ClickKit toggle. It is trackpad-only; Magic Mouse taps are ignored.
- **Dock quit:** middle-click a running app's Dock icon to quit; hold Option to force quit. Finder's own Dock icon is never quit. Works with updater-based apps such as Discord, Slack, and VS Code whose Dock tile points at `/Applications` while the live app runs from a versioned folder.
- **Running in Background (macOS 27):** if an app quits but stays in the Dock as "Running in Background", middle-click its icon again to stop the background activity and remove it (on by default). The first click still quits the app.
- **Finder windows:** middle-click Finder's Dock icon to close all Finder windows (on by default).
- **Magic Mouse edge and palm fingers:** ignores fingers resting on the edge or the rear palm-rest area (on by default).
- **Auto-hide menu bar icon:** hides 10 seconds after the panel closes; launch ClickKit again to reveal it.

## Settings

ClickKit's menu bar panel has these toggles:

- Two-finger right click (Magic Mouse)
- Three-finger middle click
- Ignore Magic Mouse edge and palm fingers
- Middle-click Dock icon to quit
- Hold Option to force quit
- Middle-click Finder Dock icon to close all windows
- Middle-click "Running in Background" icon to stop it
- Auto-hide menu bar icon
- Launch at login

Three-finger tap is not a ClickKit toggle: on a trackpad it mirrors macOS **Tap to click** and turns off automatically when Tap to click is off.

ClickKit warns when a macOS setting conflicts with an enabled gesture: Three Finger Drag, Look up & data detectors, or Magic Mouse Secondary click. Fix it in System Settings or turn the matching ClickKit gesture off.

## Notes

- Accessibility permission is required; only you can grant it in System Settings.
- ClickKit has no Dock icon, no windows, no network access, and no telemetry.
- It never changes Trackpad, Mouse, or Accessibility gesture settings; it only reads them (Tap to click and conflict checks).
- Build manually with `./build.sh`; it signs with the first Apple Development identity in your keychain, or ad-hoc if none is installed. Ad-hoc rebuilds may require re-granting Accessibility.
- Release packaging: `./make-dmg.sh` builds a universal `dist/ClickKit.dmg`. With a Developer ID Application identity and `NOTARY_PROFILE` set, it signs with hardened runtime, notarizes, and staples the DMG.
- Debug logging: `CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit`.

## Credits and license

ClickKit is free software under the **GNU General Public License v3.0**; see `LICENSE` and [`CREDITS.md`](CREDITS.md). Public binary distributions must keep the corresponding source available under GPL-3.0 with these notices intact.

- Middle-click recognition, touch-frame tracking, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors (GPL-3.0).
- Dock-tile middle-click quit/force quit, the conservative Dock item lookup, Finder close-all from the Dock, and the per-contact three-finger tap recognizer are adapted from [MiddleQuit](https://github.com/LoopyDev/MiddleQuit), Copyright (C) 2025-2026 LoopyDev, licensed under GPL-3.0 or later. ClickKit uses its own name, icon, panel, and implementation; MiddleQuit's branding is not used.
- MiddleQuit's Dock quit and Finder close-all behavior require no permission beyond Accessibility.
- The two-finger right-click feature, Magic Mouse-only edge safe area, Finder Dock-icon close-all, macOS 27 Running in Background stop, trackpad three-finger tap, device classification, conflict detection, SwiftUI panel, Icon Composer icon, lifecycle/self-healing code, and menu were written for this project.

Not affiliated with or endorsed by Apple.
