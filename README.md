# ClickKit

Two-finger right click, three-finger middle click, Dock quit, and Finder close-all for macOS.

macOS 14 or later. Magic Mouse and/or trackpad. GPL-3.0 licensed.

<div align="center">

<br>

<img src="assets/icon.png" alt="" width="128" height="128" />

<h2>ClickKit</h2>

Tiny menu bar gestures for Magic Mouse and trackpad.

</div>

## Install from source

Requires Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/yashwanth941v/clickkit.git
cd clickkit
./install.sh
```

Then enable ClickKit in System Settings:

- **macOS 26/27:** Privacy & Security > System & App Protection Override
- **macOS 14/15:** Privacy & Security > Accessibility

Run `./verify.sh` to confirm setup. `./uninstall.sh` removes the app, preferences, status file, login item, and Accessibility entry.

No prebuilt DMG yet; build from source for now.

### For AI agents

Point your agent at this repo and tell it to follow `AGENTS.md`. Example prompt:

> Install ClickKit from https://github.com/yashwanth941v/clickkit by following `AGENTS.md`, verify it with `./verify.sh`, and walk me through the Accessibility permission and smoke test.

The scripts are non-interactive and safe to re-run. Live setup state is written to `~/Library/Application Support/ClickKit/status.json`.

## Gestures

| Device | Fingers | Action |
| --- | --- | --- |
| Magic Mouse | 1 | Left click (native) |
| Magic Mouse | 2 | Right click |
| Magic Mouse / trackpad | 3 | Middle click |
| Trackpad | 2 | Stays native (System Settings) |
| Magic Mouse / trackpad | 3-finger tap | Middle click (optional, off by default) |

- **Dock quit:** middle-click a running app's Dock icon to quit; hold Option to force quit. Finder's own Dock icon is never quit.
- **Finder windows:** middle-click a Finder window or Finder's Dock icon to close all Finder windows (off by default).
- **Magic Mouse edge fingers:** ignores fingers resting on the edge (on by default).
- **Auto-hide menu bar icon:** hides 10 seconds after the panel closes; launch ClickKit again to reveal it.

## Settings

ClickKit's menu bar panel has these toggles:

- Two-finger right click (Magic Mouse)
- Three-finger middle click
- Three-finger tap = middle click
- Ignore Magic Mouse edge fingers
- Middle-click Dock icon to quit
- Hold Option to force quit
- Close all Finder windows on middle-click
- Auto-hide menu bar icon
- Launch at login

ClickKit warns when a macOS setting conflicts with an enabled gesture: Three Finger Drag, Look up & data detectors, or Magic Mouse Secondary click. Fix it in System Settings or turn the matching ClickKit gesture off.

## Notes

- Accessibility permission is required; only you can grant it in System Settings.
- ClickKit has no Dock icon, no windows, no network access, and no telemetry.
- It never changes Trackpad, Mouse, or Accessibility gesture settings.
- Build manually with `./build.sh`; it signs with the first Apple Development identity in your keychain, or ad-hoc if none is installed. Ad-hoc rebuilds may require re-granting Accessibility.
- Debug logging: `CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit`.

## Credits and license

ClickKit is free software under the **GNU General Public License v3.0**; see `LICENSE`. Public binary distributions must keep the corresponding source available under GPL-3.0 with these notices intact.

- Middle-click recognition, touch-frame tracking, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors (GPL-3.0).
- Dock-tile middle-click quit/force quit, the conservative Dock item lookup, and the per-contact three-finger tap recognizer are adapted from [MiddleQuit](https://github.com/LoopyDev/MiddleQuit), Copyright (C) 2025-2026 LoopyDev, licensed under GPL-3.0 or later. ClickKit uses its own name, icon, panel, and implementation; MiddleQuit's branding is not used.
- MiddleQuit's Dock quit and Finder close-all behavior require no permission beyond Accessibility.
- The two-finger right-click feature, Magic Mouse-only edge safe area, Finder middle-click close-all, device classification, conflict detection, SwiftUI panel, Icon Composer icon, lifecycle/self-healing code, and menu were written for this project.

Not affiliated with or endorsed by Apple.
