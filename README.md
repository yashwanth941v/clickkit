# ClickKit

A tiny, lightweight macOS menu bar app that adds the gestures macOS does not give you out of the box, and leaves the rest to System Settings:

- **Magic Mouse:** two-finger right click and three-finger middle click
- **Trackpad:** three-finger middle click only; right click, tap, and edge behavior stay native
- Optional **Three-finger tap** for middle click (off by default)
- **Ignore Magic Mouse edge fingers** (on by default; Magic Mouse only) so a finger resting on the curved edge does not turn a single-finger click into a right click
- **Dock quit:** middle-click a running app's Dock icon to quit it; hold Option to force quit (on by default). Three-finger tap quits Dock icons too, but only while the Three-finger tap toggle is on.
- **Finder windows:** middle-click a Finder window or the Finder Dock icon to close all Finder windows (off by default)
- **Auto-hide menu bar icon** (off by default): hides the icon 10 seconds after the panel closes; launching ClickKit again brings it back while the app keeps running in the background

The app is a native SwiftUI + AppKit menu bar utility with a Liquid Glass panel, SF Symbols, and an Icon Composer app icon (light, dark, and tinted variants). No Dock icon, no windows, no network, no telemetry.

## For AI agents

Point your agent at this repo and it can install and verify ClickKit using the machine-readable runbook. For example:

> Install ClickKit from https://github.com/yashwanth941v/clickkit by following `AGENTS.md`, verify it with `./verify.sh`, and walk me through the Accessibility permission and physical smoke test.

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
```

Grant Accessibility permission when prompted:

- **macOS 26/27:** System Settings > Privacy & Security > System & App Protection Override > add **ClickKit** with `+`, enable it, authenticate.
- **macOS 14/15:** System Settings > Privacy & Security > Accessibility > enable **ClickKit**, authenticate.

ClickKit polls for permission and starts working immediately after it is granted. Then run `./verify.sh`; it exits 0 once setup is complete. Open the menu bar icon (a pointer glyph, SF Symbol `cursorarrow`). If a conflicting macOS gesture setting is enabled, ClickKit shows a native alert explaining what to turn off.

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

- **Header:** white SF Symbol `cursorarrow` glyph, app name, and a one-line summary of the active gestures (or "Accessibility access needed" / "All gestures are off").
- **Allow Accessibility access** callout with **Open System Settings…** until permission is granted.
- **Conflicting settings** callout with **Review…** when a conflicting macOS setting is detected.
- **Mouse & Trackpad section:**
  - Two-finger right click (Magic Mouse)
  - Three-finger middle click
  - Three-finger tap = middle click (disabled while middle click is off; off by default)
  - Ignore Magic Mouse edge fingers
- **Dock section:**
  - Middle-click Dock icon to quit
  - Hold Option to force quit (disabled while Dock quit is off)
  - Close all Finder windows on middle-click
- **Auto-hide menu bar icon** and **Launch at login** rows follow without a section heading.
- **Quit ClickKit** full-width capsule button.

All controls are native SwiftUI checkboxes/buttons with the system window material; the only SF Symbols are the header pointer glyph (`cursorarrow`, rendered white) and the permission/conflict callout icons. The menu bar label is a solid white `cursorarrow` image (not a template) nudged slightly upward and left-padded for optical alignment with neighboring menu bar icons; it dims through its alpha channel when permission is missing or both gestures are off, and stays white in dark, light, and highlighted menu bar states.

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
- **Three-finger tap** uses a per-contact recognizer (maximum 350 ms, maximum travel 0.06, exactly three contacts at peak, cancelled by a swipe or a physical click). It is off by default because most users prefer a physical three-finger click. The toggle is respected everywhere: when it is off, a three-finger tap does nothing at all, Dock included. When it is on, a tap becomes a middle click — which quits an app over a Dock icon or closes Finder windows over a Finder window if those actions are enabled.
- **Dock quit:** middle-clicking a running app's Dock icon — with a real middle button, Magic Mouse three-finger click, trackpad three-finger click, or three-finger tap while that toggle is on — quits it. Hold Option to force quit when **Hold Option to force quit** is on. The click is swallowed so the Dock never sees it. Dock folders, minimized windows, the Trash, ambiguous duplicate running copies, and Finder's own Dock tile are ignored for quitting; Finder keeps running and keeps its Dock indicator.
- **Finder windows:** with **Close all Finder windows on middle-click** on, a plain middle click anywhere over a Finder window — or on Finder's own Dock icon — closes every Finder window via Accessibility, activates Finder when windows were closed, and swallows the click. Off by default so middle-click folder/link actions in Finder keep working for new users.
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
- When none of these settings is enabled, no alert appears.

## How it works

- **Device detection:** at startup ClickKit matches each `MultitouchSupport.framework` device to its IOKit `AppleMultitouchDevice` description. A Magic Mouse touch surface is taller than it is wide; trackpads are wider than tall. Each frame is handled per device, so Magic Mouse and trackpad behavior never mix.
- **Finger count** comes from the Magic Mouse / trackpad touch surface through Apple's private `MultitouchSupport.framework`, the same source MiddleClick uses. Only the finger count and normalized touch positions (for the Magic Mouse edge band and, when enabled, the current tap gesture) are inspected transiently in memory. Nothing is stored, logged, or sent anywhere.
- **Clicks** are handled by a `CGEvent` tap at the HID level:
  - Magic Mouse with two active fingers and Two-finger right click on: rewrites `leftMouseDown` in place to `rightMouseDown` (plus matching drag/up events).
  - Any supported device with three active fingers and Three-finger middle click on: rewrites left or right clicks in place to `otherMouseDown` with button number 2 (middle button), using the same technique as MiddleClick.
  - Trackpad with two fingers: left untouched, so macOS handles it natively.
  - There is no polling, no extra click, and no synthetic click for physical clicks: the event is converted before any app sees it, so added latency is effectively zero.
- **Dock quit and Finder close:** a second lightweight session-level tap watches only middle-button down/up events (created only while Middle-click Dock icon to quit or Close all Finder windows on middle-click is on). On a middle click it asks Accessibility for the element under the pointer:
  - over a running app's Dock tile (application Dock item subrole, matched by bundle URL to a single running process): quits or force quits it and swallows the click and its matching up event; Finder's own Dock tile is never quit;
  - over a Finder window (an ancestor has the window role), or on Finder's Dock tile while Close all Finder windows on middle-click is on: closes all Finder windows via their Accessibility close buttons, activates Finder when at least one window closed so it stays visibly running, and swallows the click;
  - anywhere else: passes the middle click through unchanged.
  No Apple Events/Automation permission is needed; Accessibility is already granted to ClickKit.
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
  - the Dock/Finder tap is event-driven and not even created unless one of its toggles is on
  - typical footprint on macOS 27: about 16 MB physical footprint idle (about 50 MB after the panel has been opened) and 0% CPU idle; no Dock icon, no background timers beyond the permission check
- **Quiet:** no Dock icon, no windows, no network, no telemetry. Just a menu bar icon.

## Requirements

- macOS 14 or newer (built and tested on macOS 27.3 arm64; `build.sh` targets the host architecture, so Intel Macs build x86_64 as well, though Intel hardware is untested).
- Xcode Command Line Tools to build. Full Xcode 26+ optional for `actool` (Icon Composer Liquid Glass icon variants).
- A Magic Mouse and/or trackpad.
  - For the Magic Mouse, turn **off** `System Settings > Mouse > Secondary click` so the right side no longer acts as right click; two-finger click is handled by ClickKit instead. ClickKit offers to point you there on first run if it is on.
  - Trackpad right click is left to System Settings > Trackpad > Secondary click.
- Accessibility permission. On macOS 27 this lives under **Privacy & Security > System & App Protection Override**: click **+**, choose `ClickKit`, select the capabilities, and authenticate. On macOS 14/15 it lives under **Privacy & Security > Accessibility**. `build.sh` signs with the first Apple Development identity in your keychain if present, otherwise ad-hoc; ad-hoc rebuilds may require re-granting Accessibility.

## Advanced defaults

Menu toggles are persisted under `com.yashwanth.clickkit` as `rightClickEnabled`, `middleClickEnabled`, `threeFingerTapEnabled`, `edgeSafeAreaEnabled`, `autoHideMenuBarIcon`, `dockQuitEnabled`, `dockForceQuitEnabled`, and `closeFinderWindowsOnMiddleClick`. The edge band width is read at launch; quit and reopen ClickKit after changing it.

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

- `Sources/ClickKitApp.swift` - SwiftUI `MenuBarExtra` app entry, status item insertion binding, white optically aligned `cursorarrow` label
- `Sources/ClickKitPanel.swift` - Liquid Glass panel layout: header, callouts, checkboxes, options, Quit
- `Sources/ClickKitModel.swift` - observable state, gesture toggles, auto-hide task, conflict alert, launch at login, status file
- `Sources/AppDelegate.swift` - app lifecycle and reopen-to-reveal handling
- `Sources/Config.swift` - thread-safe preferences (gesture toggles, edge safe area, auto-hide)
- `Sources/Conflicts.swift` - reads macOS settings and reports conflicting gestures
- `Sources/Engine.swift` - lifecycle, wake/device/session notifications, self-healing restarts
- `Sources/TouchMonitor.swift` - registers MultitouchSupport devices per kind; tracks finger counts, Magic Mouse edge filtering, and optional three-finger tap
- `Sources/ClickTap.swift` - event tap; rewrites Magic Mouse two-finger clicks and three-finger clicks in place
- `Sources/DockQuit.swift` - Dock-tile Accessibility lookup, middle-click Dock quit/force quit, Finder close-all windows, and the session tap that intercepts middle clicks
- `Sources/Multitouch.swift` - minimal shims and touch layout for the private framework
- `Sources/SystemPermissions.swift`, `Sources/AccessibilityMonitor.swift` - Accessibility trust check/polling and settings URL
- `Sources/Log.swift` - stderr logger
- `Resources/Info.plist` - agent app (`LSUIElement`) bundle metadata
- `Resources/AppIcon.icon` - Icon Composer document (`cursorarrow` SF Symbol glass glyph on an understated slate gradient, nudged slightly right for optical alignment; the arrow stays white in light, dark, and tinted appearances)
- `Resources/AppIcon.icns` - checked-in fallback icon for CLT-only builds
- `build.sh` - compiles Swift, compiles the Icon Composer document with `actool` (or falls back to `.icns`), signs the bundle into `build/`
- `install.sh`, `verify.sh`, `uninstall.sh` - agent-friendly installation, verification, and cleanup
- `AGENTS.md` - machine-readable install/setup runbook for AI agents
- `LICENSE` - GNU General Public License v3.0

## Credits and license

ClickKit is free software under the **GNU General Public License v3.0** (see `LICENSE`). Public binary distributions must keep the corresponding source available under GPL-3.0 with these notices intact.

- Middle-click recognition, touch-frame tracking, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors (GPL-3.0).
- Dock-tile middle-click quit/force quit, the conservative Dock item lookup, and the per-contact three-finger tap recognizer are adapted from [MiddleQuit](https://github.com/LoopyDev/MiddleQuit), Copyright (C) 2025-2026 LoopyDev, licensed under GPL-3.0 or later. ClickKit uses its own name, icon, panel, and implementation; MiddleQuit's branding is not used.
- MiddleQuit's Dock quit and Finder close-all behavior do not require any additional permission beyond Accessibility; ClickKit never modifies Trackpad, Mouse, or Accessibility gesture settings itself.
- The two-finger right-click feature, Magic Mouse-only edge safe area, Finder middle-click close-all, device classification, conflict detection, SwiftUI panel, Icon Composer icon, lifecycle/self-healing code, and menu were written for this project.

### Licensing notes for public release

- Because MiddleClick and MiddleQuit are GPL-3.0 (MiddleQuit is GPL-3.0-or-later), a derivative that incorporates their code or is based on it must be distributed under GPL-3.0 with source and copyright notices. ClickKit already is; there is no separate "workaround" needed: keep this repo public with `LICENSE`, these credits, and tag releases so the binary and matching source stay together.
- Do not use MiddleQuit's name, icon, or other trademarks for ClickKit; the functionality (quit apps by middle-clicking Dock icons, force quit with a modifier, three-finger tap) is fine to implement independently/with attribution.
- If you ever want a permissive (non-GPL) ClickKit, the GPL-derived MiddleClick/MiddleQuit code would need to be replaced with independent implementations and permission from their authors.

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
