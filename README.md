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

```text
Install ClickKit from https://github.com/yashwanth941v/clickkit on this Mac by following AGENTS.md.
Prefer the prebuilt DMG from the latest GitHub release; if you need to build from source and
Xcode Command Line Tools are missing, ask me before installing them.
Handle the setup, tell me when to grant Accessibility, and explain any Open Anyway prompt from
macOS so I can approve it.
Verify everything and walk me through the final smoke test.
```

### Manual

1. [Download ClickKit.dmg](https://github.com/yashwanth941v/clickkit/releases/latest/download/ClickKit.dmg).
2. Open the DMG and drag ClickKit to Applications.
3. Open ClickKit and grant Accessibility permission in System Settings:
   - **macOS 26/27:** Privacy & Security > System & App Protection Override
   - **macOS 14/15:** Privacy & Security > Accessibility

ClickKit uses a self-signed **ClickKit Code Signing** certificate and is not notarized by Apple. macOS may block the first launch. If you trust the source and downloaded the app from this repository, move it to Applications, try opening it, then look for **Open Anyway** in System Settings > Privacy & Security. Only grant Accessibility if you trust ClickKit to handle clicks and control apps.

### From source

Requires Xcode Command Line Tools (`xcode-select --install`) and `git`.

```sh
git clone https://github.com/yashwanth941v/clickkit.git
cd clickkit
./install.sh
```

Then grant Accessibility permission as above and run `./verify.sh` to confirm setup. `./uninstall.sh` removes the app, preferences, status file, login item, and Accessibility entry.

## Updating

ClickKit updates on demand and never checks in the background.

1. Open the ClickKit menu bar panel and click **Check for Updates…** (the current version is shown next to it).
2. If a newer release exists, choose **Install Update**. ClickKit downloads `ClickKit.dmg` from GitHub Releases, checks its SHA-256 checksum and signing certificate before mounting it, then verifies the app inside before replacing and reopening ClickKit.
3. Your settings are kept. macOS may ask you to approve Accessibility again. If verification fails, keep your current copy and report the error. Local builds signed with another identity need a manual update.

You can also download the latest DMG and drag it over `/Applications/ClickKit.app`. **Check for Updates…** is the only time ClickKit contacts the network.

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
- **Finder windows:** middle-click Finder's Dock icon to close all Finder windows (on by default).
- **Magic Mouse edge and palm touches:** ignores fingers resting on the edge or the rear palm-rest area (on by default).
- **Auto-hide menu bar icon:** hides 10 seconds after the panel closes; launch ClickKit again to reveal it.

## Settings

ClickKit's menu bar panel has these toggles:

- Two-finger right click (Magic Mouse)
- Three-finger middle click
- Ignore Magic Mouse edge and palm touches
- Middle-click Dock icon to quit
- Hold Option to force quit
- Close all Finder windows from Dock icon
- Auto-hide menu bar icon
- Launch at login

The panel footer shows **Check for Updates…** and the installed version. Updates are manual only; nothing checks in the background.

Three-finger tap is not a ClickKit toggle: on a trackpad it mirrors macOS **Tap to click** and turns off automatically when Tap to click is off.

ClickKit warns when a macOS setting conflicts with an enabled gesture: Three Finger Drag, Look up & data detectors, or Magic Mouse Secondary click. Fix it in System Settings or turn the matching ClickKit gesture off.

## Notes

- Accessibility permission is required; only you can grant it in System Settings.
- ClickKit has no Dock icon, no windows, and no telemetry. It only contacts GitHub Releases when you click **Check for Updates…**; it never checks in the background.
- It never changes Trackpad, Mouse, or Accessibility gesture settings; it only reads them (Tap to click and conflict checks).
- Build manually with `./build.sh`. It signs with a Developer ID Application identity if present, then the self-signed **ClickKit Code Signing** certificate, then an Apple Development identity, or ad-hoc if none is installed. Use the same signing identity for updates to reduce permission prompts.
- Release packaging: `./make-dmg.sh` builds a universal `dist/ClickKit.dmg`. With a Developer ID Application identity and `NOTARY_PROFILE` set, it signs with hardened runtime, notarizes, and staples the DMG; otherwise it signs the app with **ClickKit Code Signing** (self-signed, not notarized). `./release.sh patch|minor|major` bumps the version, builds the DMG and its `.sha256`, commits, tags, pushes, and publishes the GitHub release.
- Debug logging: `CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit`.

## Testing

Run `./Tests/run.sh` for offline regression tests. After building a signed DMG, run `./Tests/run.sh --signed` to check signature handling too. Run `./verify.sh` separately to check the installed app. Before a release, test actual gestures and a downloaded update on a second Mac.

## Credits and license

ClickKit is free software under the **GNU General Public License v3.0**; see `LICENSE` and [`CREDITS.md`](CREDITS.md). Public binary distributions must keep the corresponding source available under GPL-3.0 with these notices intact.

- Middle-click recognition, touch-frame tracking, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors (GPL-3.0).
- Dock-tile middle-click quit/force quit, the conservative Dock item lookup, Finder close-all from the Dock, and the per-contact three-finger tap recognizer are adapted from [MiddleQuit](https://github.com/LoopyDev/MiddleQuit), Copyright (C) 2025-2026 LoopyDev, licensed under GPL-3.0 or later. ClickKit uses its own name, icon, panel, and implementation; MiddleQuit's branding is not used.
- MiddleQuit's Dock quit and Finder close-all behavior require no permission beyond Accessibility.
- The two-finger right-click feature, Magic Mouse-only edge safe area, Finder Dock-icon close-all, device classification, conflict detection, SwiftUI panel, Icon Composer icon, lifecycle/self-healing code, and menu were written for this project.

Not affiliated with or endorsed by Apple.
