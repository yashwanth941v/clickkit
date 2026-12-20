# AGENTS.md

Instructions for AI agents asked to install ClickKit on a Mac from this repo.

## Goal

Install **ClickKit**, a tiny macOS menu bar utility that adds:

- **Magic Mouse:** two-finger right click and three-finger middle click
- **Trackpad:** three-finger middle click only (two-finger right click and edge behavior stay native in System Settings)
- Optional three-finger tap for middle click (off by default)
- Optional Magic Mouse edge safe area so a finger resting on the edge does not turn a single-finger click into a right click (on by default, Magic Mouse only)
- Optional auto-hide menu bar icon: hides the icon 10 seconds after the panel closes; launching ClickKit again brings it back while the app keeps running.
- **Dock quit:** middle-click or three-finger tap a running app's Dock icon to quit it; hold Option to force quit (on by default).
- **Finder windows:** middle-click a Finder window or the Finder Dock icon to close all Finder windows (off by default).

The app is a menu bar-only (`LSUIElement`) SwiftUI + AppKit app. It requires Accessibility permission to rewrite clicks, which a human must grant in System Settings. Everything else is scriptable.

## Supported environment

- macOS 14 or newer (tested on macOS 27.3 arm64; `build.sh` targets the host architecture, so Intel Macs build x86_64 as well, though Intel hardware is untested).
- Xcode Command Line Tools (`swiftc`, `codesign`, `xcrun`, `python3`).
- Full Xcode is optional: it provides `actool` for rebuilding the Icon Composer Liquid Glass icon (`Resources/AppIcon.icon`); otherwise `build.sh` uses the checked-in `Resources/AppIcon.icns`.
- A logged-in GUI session for the app to show its menu bar panel and System Settings prompts.

## Agent install procedure

Run these steps in order from a shell on the target Mac.

1. **Preflight**

   ```sh
   uname -s
   sw_vers -productVersion
   xcode-select -p
   command -v swiftc codesign python3
   ```

   If `xcode-select -p` fails, run `xcode-select --install` yourself, tell the user to approve the system installer dialog, and wait until the tools are available. Do not claim success without the tools.

2. **Get the repo**

   ```sh
   git clone https://github.com/yashwanth941v/clickkit.git
   cd clickkit
   ```

   If already in a checkout, just `cd` into it and `git pull --ff-only`.

3. **Install and launch**

   ```sh
   ./install.sh
   ```

   `install.sh` is non-interactive, idempotent, and safe to re-run. It builds `ClickKit.app`, stops any running copy, installs to `/Applications/ClickKit.app` (or `~/Applications/ClickKit.app` if `/Applications` is not writable), launches it, and opens the Accessibility settings pane. Pass `--no-open-settings` if the user does not want System Settings opened automatically.

4. **Human-only step: Accessibility permission**

   Tell the user to enable ClickKit:

   - **macOS 26/27:** System Settings > Privacy & Security > System & App Protection Override > add **ClickKit** with `+`, enable it, authenticate.
   - **macOS 14/15:** System Settings > Privacy & Security > Accessibility > enable **ClickKit**, authenticate.

   ClickKit's panel also has an **Open System Settings…** button until access is granted. The app polls for permission and starts working automatically; no relaunch is needed.

   Poll the machine-readable status file until `"accessibilityGranted": true`:

   ```sh
   cat "$HOME/Library/Application Support/ClickKit/status.json"
   ```

   Never claim permission was granted until that field is `true` (`./verify.sh` checks it). Do not attempt to edit TCC databases or grant Accessibility by script.

5. **Conflicts (only if reported)**

   ClickKit reads (never writes) three macOS preferences and reports conflicts in `status.json` under `"conflicts"` and in the app's **Conflicting settings** callout/alert:

   | Conflict id | macOS setting | What the user should do |
   | --- | --- | --- |
   | `threeFingerDrag` | Accessibility > Pointer Control > Trackpad Options… > Dragging style: Three Finger Drag | Turn it off / pick another dragging style in System Settings, or turn off **Three-finger middle click** in ClickKit |
   | `threeFingerTapLookUp` | Trackpad > More Gestures > Look up & data detectors: Tap with three fingers | Set it to **Tap with one finger** or **Off**, or turn off **Three-finger tap = middle click** in ClickKit |
   | `magicMouseSecondaryClick` | Mouse > Secondary click | Turn **Secondary click** off in System Settings, or turn off **Two-finger right click (Magic Mouse)** in ClickKit |

   Only the user can change these in System Settings. The app's alert has an **Open System Settings** button for them. Re-check status after they change settings. `./verify.sh` fails while any conflict remains.

6. **Optional preferences**

   The user can toggle these in ClickKit's panel (defaults in parentheses):

   - **Mouse & Trackpad:** Two-finger right click (Magic Mouse), Three-finger middle click, Three-finger tap = middle click (off), Ignore Magic Mouse edge fingers (on)
   - **Dock:** Middle-click Dock icon to quit (on), Hold Option to force quit (on), Close all Finder windows on middle-click (off by default)
   - **Below the Dock section (no heading):** Auto-hide menu bar icon (off; hides the icon 10 s after closing the panel and launching ClickKit again reveals it while the engine keeps running), Launch at login (off unless already registered; a human click in the panel is the simplest way; do not silently add login items)

   For headless changes, preferences live under `com.yashwanth.clickkit`:

   ```sh
   defaults write com.yashwanth.clickkit threeFingerTapEnabled -bool true
   defaults write com.yashwanth.clickkit autoHideMenuBarIcon -bool true
   defaults write com.yashwanth.clickkit edgeSafeAreaEnabled -bool false
   defaults write com.yashwanth.clickkit dockQuitEnabled -bool true
   defaults write com.yashwanth.clickkit dockForceQuitEnabled -bool true
   defaults write com.yashwanth.clickkit closeFinderWindowsOnMiddleClick -bool true
   ```

   The app reads toggle changes in the panel immediately; `edgeMargin` (default `0.05`, clamped `0...0.25`, Magic Mouse only) is read at launch. Quit and reopen ClickKit after editing defaults directly, for example `pkill -x ClickKit && open /Applications/ClickKit.app`.

7. **Verify**

   ```sh
   ./verify.sh
   ```

   It must exit 0. Checks: app installed, signature valid, bundle id/version, running process, status file present, Accessibility granted, no conflicting settings. `verify.sh` also prints gesture toggles, auto-hide state, and launch-at-login state.

8. **Physical smoke test (ask the user)**

   An agent cannot synthesize MultitouchSupport finger gestures. Ask the user to try:

   - Magic Mouse: one-finger click = left click, two-finger click = right click, three-finger click = middle click.
   - Trackpad: two-finger click stays native; three-finger click = middle click; if Three-finger tap = middle click is on, three-finger tap = middle click.
   - Dock: open a disposable app, then middle-click its Dock icon; it quits. Hold Option while middle-clicking to force quit. Three-finger tap quits a Dock icon only when Three-finger tap = middle click is also on.
   - Finder: with a Finder window open, middle-click anywhere in the window or on Finder's own Dock icon; all Finder windows close, Finder stays running with its Dock dot, and middle-clicking Finder's Dock icon never quits Finder (only when Close all Finder windows on middle-click is on).
   - If Auto-hide menu bar icon is on: open the panel, close it, wait 10 s (icon hides), run `open -a ClickKit` or launch the app again (icon returns), and confirm gestures still work while hidden.

## Status file

`~/Library/Application Support/ClickKit/status.json` is written by the app only when state changes. Example:

```json
{
  "accessibilityGranted": true,
  "autoHideMenuBarIcon": false,
  "build": "3",
  "bundleIdentifier": "com.yashwanth.clickkit",
  "closeFinderWindowsOnMiddleClick": false,
  "conflicts": [],
  "dockForceQuitEnabled": true,
  "dockQuitEnabled": true,
  "edgeSafeAreaEnabled": true,
  "iconVisible": true,
  "launchAtLogin": true,
  "middleClickEnabled": true,
  "pid": 12345,
  "rightClickEnabled": true,
  "threeFingerTapEnabled": false,
  "updatedAt": "2026-12-20T11:00:00Z",
  "version": "2.3.0"
}
```

## Useful commands

- Rebuild and reinstall: `./install.sh --no-open-settings`
- Verify: `./verify.sh`
- Open the settings pane: `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"`
- Stop: `pkill -x ClickKit`
- Start / reveal hidden icon: `open -a /Applications/ClickKit.app`
- Debug logs (stderr): `CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit` or `open -n /Applications/ClickKit.app --env CLICKKIT_DEBUG=1 --stdout /tmp/clickkit.log --stderr /tmp/clickkit.log`
- Uninstall: `./uninstall.sh`

## Files

- `install.sh` - build + install + launch + open permission pane
- `verify.sh` - automated checks and status report
- `uninstall.sh` - remove app, preferences, status file, login item, TCC entry
- `build.sh` - compile Swift sources, compile Icon Composer icon (or fallback `.icns`), sign
- `make-dmg.sh` - build universal DMG; notarize when Developer ID + `NOTARY_PROFILE` are available
- `Sources/` - SwiftUI menu bar app (`ClickKitApp`, `ClickKitPanel`, `ClickKitModel`), engine/taps/touch/config/conflict detection, and `DockQuit.swift` (Dock-tile middle-click quit / Finder-window close all)
- `Resources/AppIcon.icon` - Icon Composer document (`cursorarrow` SF Symbol glass glyph on slate, nudged slightly right for optical alignment; white arrow in light, dark, and tinted appearances)
- `Resources/AppIcon.icns` - checked-in fallback icon for Command Line Tools-only builds
- `Resources/Info.plist` - bundle metadata

## Failure handling

- `error: swiftc/codesign not found` or `xcode-select -p` fails: install Xcode Command Line Tools and retry.
- `ClickKit.app not found in /Applications or ~/Applications`: run `./install.sh` from the repo root.
- `Accessibility permission is not granted yet`: the user has not enabled ClickKit in System Settings yet; guide them to the pane and re-run `./verify.sh`. On macOS 27 it is **System & App Protection Override**, not the old Accessibility list.
- `conflicting macOS settings are enabled`: guide the user through the conflict table above and re-run `./verify.sh`.
- `status file missing`: the app is not running or was not launched from `/Applications/ClickKit.app`; run `open /Applications/ClickKit.app` and retry.
- `code signature invalid`: reinstall with `./install.sh`. If the user built locally with ad-hoc signing, re-grant Accessibility after rebuilds.
- Icon hidden after enabling Auto-hide: run `open -a /Applications/ClickKit.app` to reveal it; the process stays running.

## Do not do

- Do not grant Accessibility by editing TCC databases or copying files into TCC directories; only the user can approve it in System Settings.
- Do not change the user's Trackpad, Mouse, or Accessibility gesture preferences directly; tell them what to turn off and let System Settings do it.
- Do not enable Launch at login behind the user's back.
- Do not delete unrelated apps, preferences, or login items.
- Do not claim the app is working until `./verify.sh` exits 0 and the user confirms the physical gestures.
- Do not remove or rewrite `LICENSE`, `AGENTS.md`, or the GPL-3.0 credits in `README.md`. ClickKit adapts GPL-3.0 code from MiddleClick and MiddleQuit; any public binary distribution must keep the corresponding source available under GPL-3.0 with those notices intact.
- Use `sudo` only if the user explicitly approves and `/Applications` is not writable (prefer installing to `~/Applications` instead).
