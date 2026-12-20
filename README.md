# ClickKit

A tiny, lightweight macOS menu bar app that adds the gestures macOS does not give you out of the box, and leaves the rest to System Settings:

- **Magic Mouse:** two-finger right click and three-finger middle click
- **Trackpad:** three-finger middle click only; right click, tap, and edge behavior stay native
- Optional **Three-finger tap** for middle click (off by default)
- **Ignore Magic Mouse edge fingers** (on by default; Magic Mouse only) so a finger resting on the curved edge does not turn a single-finger click into a right click
- **Auto-hide menu bar icon** (off by default): hides the icon 10 seconds after the panel closes; launching ClickKit again brings it back while the app keeps running in the background

The app is a native SwiftUI + AppKit menu bar utility with a Liquid Glass panel, SF Symbols, and an Icon Composer app icon (light, dark, and tinted variants). No Dock icon, no windows, no network, no telemetry.

## For AI agents

Point your agent at this repo and it can install and verify ClickKit using the machine-readable runbook:

- [`AGENTS.md`](AGENTS.md) - full install, permission, conflict-resolution, verification, and smoke-test instructions for agents
- `./install.sh` - non-interactive, idempotent build + install to `/Applications` + launch + open the Accessibility pane
- `./verify.sh` - checks app, signature, running process, status file, Accessibility permission, and conflicting macOS settings; exits 0 only when setup is complete
- `./uninstall.sh` - removes app, preferences, status file, login item, and TCC entry

The app writes `~/Library/Application Support/ClickKit/status.json` whenever state changes so agents and scripts can check permission and conflict state without guessing.

## Install

### Manual

Requires macOS 14 or newer and Xcode Command Line Tools (`swiftc`, `codesign`, `xcrun`). Full Xcode is optional (used for `actool` to rebuild the Liquid Glass Icon Composer variants; otherwise the checked-in `Resources/AppIcon.icns` is used).

```sh
git clone https://github.com/yashwanth941v/clickkit.git
cd clickkit
./install.sh
./verify.sh
```

Then grant Accessibility permission when prompted:

- **macOS 26/27:** System Settings > Privacy & Security > System & App Protection Override > add **ClickKit** with `+`, enable it, authenticate.
- **macOS 14/15:** System Settings > Privacy & Security > Accessibility > enable **ClickKit**, authenticate.

ClickKit polls for permission and starts working immediately after it is granted. Then open the menu bar icon (a pointer glyph, SF Symbol `cursorarrow`). If a conflicting macOS gesture setting is enabled, ClickKit shows a native alert explaining what to turn off.

### Build and install manually

```sh
./build.sh
ditto build/ClickKit.app /Applications/ClickKit.app
open /Applications/ClickKit.app
```

`build.sh` signs with the first `Apple Development` identity in your keychain, or falls back to ad-hoc signing. Ad-hoc rebuilds may require re-granting Accessibility.

To rebuild after changing source:

```sh
./build.sh
pkill -x ClickKit
ditto build/ClickKit.app /Applications/ClickKit.app
open /Applications/ClickKit.app
```

## Panel

Clicking the menu bar icon opens a compact 320pt Liquid Glass panel:

- **Header:** SF Symbol `cursorarrow`, app name, and a one-line summary of the active gestures (or "Accessibility access needed" / "All gestures are off").
- **Allow Accessibility access** callout with **Open System Settings…** until permission is granted.
- **Conflicting settings** callout with **Review…** when a conflicting macOS setting is detected.
- **Gesture checkboxes:**
  - Two-finger right click
  - Three-finger middle click
  - Three-finger tap (disabled while middle click is off; off by default)
  - Caption: "Two-finger right click and edge protection apply to Magic Mouse. Trackpad clicks stay native."
- **Options:**
  - Ignore Magic Mouse edge fingers
  - Auto-hide menu bar icon
  - Launch at login
- **Quit ClickKit** full-width capsule button.

All controls are native SwiftUI checkboxes/buttons with the system window material; the only SF Symbols are the header pointer glyph (`cursorarrow`) and the permission/conflict callout icons. The menu bar label is a template `cursorarrow` SF Symbol that dims through its alpha channel when permission is missing or both gestures are off.

## Gestures

| Device | Fingers | Action | Handled by |
| --- | --- | --- | --- |
| Magic Mouse / trackpad | 1 | Left click | macOS (native) |
| Trackpad | 2 | Right click | macOS System Settings (native; ClickKit passes it through) |
| Magic Mouse | 2 | Right click | ClickKit (left click rewritten to right click) |
| Magic Mouse / trackpad | 3 | Middle click | ClickKit (left or right click rewritten to button 2) |
| Magic Mouse / trackpad | 3 tap | Middle click | ClickKit, only if **Three-finger tap** is on |

- **Magic Mouse edge safe area (on by default):** fingers resting in the outer 5% band of the Magic Mouse touch surface on any side are ignored when counting fingers. A finger resting along the right edge no longer turns a single-finger click into a two-finger right click, and it does not break a two-finger or three-finger click either. Calibrated on a Magic Mouse where a resting edge finger sits at x≈0.99 while deliberate fingers stay between x≈0.15 and x≈0.91.
- **Trackpad stays native:** ClickKit does not apply the edge safe area, does not convert two-finger clicks, and does not touch scroll/swipe gestures. Use System Settings > Trackpad for secondary click and edge behavior.
- **Three-finger tap** mirrors MiddleClick's tap detection (300 ms maximum, 0.05 maximum summed normalized movement), fixed to three fingers. It is off by default because most users prefer a physical three-finger click.
- **Auto-hide menu bar icon:** when enabled, the icon disappears 10 seconds after the panel closes (or after the app is reopened/revealed without opening the panel). While the panel is open the icon stays put. Launching ClickKit again (`open -a ClickKit`) reveals the icon; the listener keeps running in the background the entire time.

## Conflicting settings

ClickKit reads (never writes) the macOS settings that overlap with its gestures:

| macOS setting | Where | Conflicts with | When ClickKit warns |
| --- | --- | --- | --- |
| **Use three finger drag** (`TrackpadThreeFingerDrag`) | Accessibility > Pointer Control > Trackpad Options… > Dragging style | Three-finger middle click | Three-finger middle click is on |
| **Look up & data detectors: Tap with three fingers** (`TrackpadThreeFingerTapGesture`) | Trackpad > More Gestures | Three-finger tap | Three-finger middle click and Three-finger tap are both on |
| **Magic Mouse Secondary click** (`MouseButtonMode` not `OneButton`) | Mouse | Two-finger right click | Two-finger right click is on |

How the prompt works:

- When Accessibility access is granted and a relevant conflict exists, ClickKit shows a native alert explaining each conflict and where to fix it. **Open System Settings** opens the closest settings pane; **Later** dismisses the alert for now.
- The alert is shown once per combination of conflicts. While any conflict remains, the **Conflicting settings** callout stays in the panel and its **Review…** button reopens the alert.
- Enabling a ClickKit option that creates a new conflict (for example turning on Three-finger tap while Look up & data detectors is set to Tap with three fingers) prompts immediately.
- When the conflicts are resolved, the dismissal is cleared, so if one is turned back on later the alert appears again.
- On the original install Mac all three settings are already off/native (`TrackpadThreeFingerDrag = 0`, `TrackpadThreeFingerTapGesture = 0`, `MouseButtonMode = OneButton`), so no alert appears.

## How it works

- **Device detection:** at startup ClickKit matches each `MultitouchSupport.framework` device to its IOKit `AppleMultitouchDevice` description. A Magic Mouse touch surface is taller than it is wide; trackpads are wider than tall. Each frame is handled per device, so Magic Mouse and trackpad behavior never mix.
- **Finger count** comes from the Magic Mouse / trackpad touch surface through Apple's private `MultitouchSupport.framework`, the same source MiddleClick uses. Only the finger count and normalized touch positions (for the Magic Mouse edge band and, when enabled, the current tap gesture) are inspected transiently in memory. Nothing is stored, logged, or sent anywhere.
- **Clicks** are handled by a `CGEvent` tap at the HID level:
  - Magic Mouse with two active fingers and Two-finger right click on: rewrites `leftMouseDown` in place to `rightMouseDown` (plus matching drag/up events).
  - Any supported device with three active fingers and Three-finger middle click on: rewrites left or right clicks in place to `otherMouseDown` with button number 2 (middle button), using the same technique as MiddleClick.
  - Trackpad with two fingers: left untouched, so macOS handles it natively.
  - There is no polling, no extra click, and no synthetic click for physical clicks: the event is converted before any app sees it, so added latency is effectively zero.
- **Self-healing:**
  - revives the event tap immediately if macOS disables it (`tapDisabledByTimeout`)
  - re-registers touch devices when an `AppleMultitouchDevice` attaches (for example Magic Mouse reconnects) and after sleep/wake
  - stops listeners when the user session resigns active and restarts them when it becomes active again
  - keeps App Nap from throttling its run loop sources, without preventing system sleep
- **Lightweight by design:**
  - one event tap and one MultitouchSupport registration; frame callbacks only do finger counting while a surface is touched
  - no polling loops for UI or auto-hide: auto-hide uses a single cancellable `Task.sleep` only when enabled and needed
  - Accessibility trust is checked once at launch, every 0.5 s until granted, then every 5 s
  - lazy SwiftUI panel: the window and views are only created while the panel is open
  - typical footprint on macOS 27: about 50 MB physical footprint idle and 0-0.1% CPU when no fingers are touching; no Dock icon, no background timers beyond the permission check
- **Quiet:** no Dock icon, no windows, no network, no telemetry. Just a menu bar icon.

## Requirements

- macOS 14 or newer (built and tested on macOS 27.3, arm64).
- Xcode Command Line Tools to build. Full Xcode 26+ optional for `actool` (Icon Composer Liquid Glass icon variants).
- A Magic Mouse and/or trackpad.
  - For the Magic Mouse, turn **off** `System Settings > Mouse > Secondary click` so the right side no longer acts as right click; two-finger click is handled by ClickKit instead. ClickKit offers to point you there on first run if it is on.
  - Trackpad right click is left to System Settings > Trackpad > Secondary click.
- Accessibility permission. On macOS 27 this lives under **Privacy & Security > System & App Protection Override**: click **+**, choose `ClickKit`, select the capabilities, and authenticate. On macOS 14/15 it lives under **Privacy & Security > Accessibility**. The app is signed with the local Apple Development identity so the grant normally survives rebuilds.

## Advanced defaults

Menu toggles are persisted under `com.yashwanth.clickkit` as `rightClickEnabled`, `middleClickEnabled`, `threeFingerTapEnabled`, `edgeSafeAreaEnabled`, and `autoHideMenuBarIcon`. The edge band width is read at launch; quit and reopen ClickKit after changing it.

```sh
# Outer fraction of the Magic Mouse touch surface ignored as the edge safe area on each side
# Default 0.05; clamped to 0...0.25
defaults write com.yashwanth.clickkit edgeMargin -float 0.05
```

## Debugging

Run the binary with `CLICKKIT_DEBUG=1` to print device classification, finger-count changes (`mouse fingers: 2 active: 1` / `trackpad fingers: 3 active: 3`), listener restarts, click conversions, and emulated taps to stderr:

```sh
CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit
```

Or launch through `open` and capture stderr to a file:

```sh
open -n /Applications/ClickKit.app --env CLICKKIT_DEBUG=1 \
  --stdout /tmp/clickkit.log --stderr /tmp/clickkit.log
```

Example lines: `touch device 0: trackpad`, `touch device 1: mouse`, `converted left click -> right click`, `converted left click -> middle click`, `emulated middle click (three-finger tap)`. When launched normally from Finder / `open`, output is discarded. Note that launching from a terminal can inherit the terminal's trust; check the menu bar icon and menu to confirm the app's own standalone state.

## Files

- `Sources/ClickKitApp.swift` - SwiftUI `MenuBarExtra` app entry, status item insertion binding, template SF Symbol label
- `Sources/ClickKitPanel.swift` - Liquid Glass panel layout: header, callouts, checkboxes, options, Quit
- `Sources/ClickKitModel.swift` - observable state, gesture toggles, auto-hide task, conflict alert, launch at login, status file
- `Sources/AppDelegate.swift` - app lifecycle and reopen-to-reveal handling
- `Sources/Config.swift` - thread-safe preferences (gesture toggles, edge safe area, auto-hide)
- `Sources/Conflicts.swift` - reads macOS settings and reports conflicting gestures
- `Sources/Engine.swift` - lifecycle, wake/device/session notifications, self-healing restarts
- `Sources/TouchMonitor.swift` - registers MultitouchSupport devices per kind; tracks finger counts, Magic Mouse edge filtering, and optional three-finger tap
- `Sources/ClickTap.swift` - event tap; rewrites Magic Mouse two-finger clicks and three-finger clicks in place
- `Sources/Multitouch.swift` - minimal shims and touch layout for the private framework
- `Sources/SystemPermissions.swift`, `Sources/AccessibilityMonitor.swift` - Accessibility trust check/polling and settings URL
- `Sources/Log.swift` - stderr logger
- `Resources/Info.plist` - agent app (`LSUIElement`) bundle metadata
- `Resources/AppIcon.icon` - Icon Composer document (`cursorarrow` SF Symbol glass glyph on an understated slate gradient; same colors in light and dark)
- `Resources/AppIcon.icns` - checked-in fallback icon for CLT-only builds
- `build.sh` - compiles Swift, compiles the Icon Composer document with `actool` (or falls back to `.icns`), signs the bundle into `build/`
- `install.sh`, `verify.sh`, `uninstall.sh` - agent-friendly installation, verification, and cleanup
- `AGENTS.md` - machine-readable install/setup runbook for AI agents
- `LICENSE` - GNU General Public License v3.0

## Credits and license

- Middle-click recognition, touch-frame tracking, tap gesture logic, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors.
- MiddleClick is licensed under the GNU General Public License v3.0. Because this project incorporates adapted code from it, this project is also licensed under **GPL-3.0**; see `LICENSE`.
- The two-finger right-click feature, Magic Mouse-only edge safe area, device classification, conflict detection, SwiftUI panel, Icon Composer icon, lifecycle/self-healing code, and menu were written for this project.

## Uninstall

```sh
./uninstall.sh
```

Or manually:

```sh
pkill -x ClickKit
rm -rf /Applications/ClickKit.app
defaults delete com.yashwanth.clickkit
rm -rf "$HOME/Library/Application Support/ClickKit"
```

Then remove it under **System Settings > General > Login Items & Extensions** (if still listed) and in **Privacy & Security > System & App Protection Override** / **Accessibility**. To reset the permission from a terminal:

```sh
tccutil reset Accessibility com.yashwanth.clickkit
```
