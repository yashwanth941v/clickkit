# ClickKit

A tiny macOS menu bar app that adds the gestures macOS does not give you out of the box, and leaves the rest to System Settings:

- **Magic Mouse:** two-finger right click and three-finger middle click
- **Trackpad:** three-finger middle click only; right click and edge behavior stay native
- Optional **three-finger tap** for middle click (off by default)
- Optional **Ignore Magic Mouse edge fingers** so a finger resting on the Magic Mouse edge does not turn a single-finger click into a right click (on by default; Magic Mouse only)

ClickKit was previously called TwoFingerRightClick. It replaces both a BetterTouchTool two-finger gesture and MiddleClick with one small app, one menu bar icon, and one Accessibility permission.

## Menu

The menu bar icon (`computermouse`) opens a short native menu with checkmark toggles:

```
Two-finger right click             ✓
Three-finger middle click          ✓
Three-finger tap
──────────────────────────────────
Ignore Magic Mouse edge fingers    ✓
Launch at login                    ✓
──────────────────────────────────
Quit ClickKit                      ⌘Q
```

- A checkmark means the option is on. Click a toggle to flip it; changes apply immediately.
- **Two-finger right click** is for the Magic Mouse. Trackpad right click stays native in System Settings.
- **Three-finger middle click** works on both Magic Mouse and trackpad.
- **Three-finger tap** is an optional extra way to middle-click (off by default). It is only available while Three-finger middle click is on.
- **Ignore Magic Mouse edge fingers** only affects the Magic Mouse; trackpad clicks are never edge-filtered.
- If both main gestures are off, the menu bar icon dims.
- Until Accessibility access is granted, the menu shows a single **Grant Accessibility Access…** item instead of the gesture controls, and the icon is dimmed.
- If ClickKit detects a conflicting macOS setting, **Resolve Conflicting Settings…** appears at the top of the menu (see [Conflicting settings](#conflicting-settings)).

## Gestures

| Device | Fingers | Action | Handled by |
| --- | --- | --- | --- |
| Magic Mouse / trackpad | 1 | Left click | macOS (native) |
| Trackpad | 2 | Right click | macOS System Settings (native; ClickKit passes it through) |
| Magic Mouse | 2 | Right click | ClickKit (left click rewritten to right click) |
| Magic Mouse / trackpad | 3 | Middle click | ClickKit (left or right click rewritten to button 2) |
| Magic Mouse / trackpad | 3 tap | Middle click | ClickKit, only if **Three-finger tap** is on |

- **Magic Mouse edge safe area (on by default):** fingers resting in the outer 5% band of the Magic Mouse touch surface on any side are ignored when counting fingers. A finger resting along the right edge no longer turns a single-finger click into a two-finger right click, and it does not break a two-finger or three-finger click either. Calibrated on a Magic Mouse where a resting edge finger sits at x≈0.99 while deliberate fingers stay between x≈0.15 and x≈0.91.
- **Trackpad stays native:** ClickKit does not apply the edge safe area, does not convert two-finger clicks, and does not touch system scroll/swipe gestures. Use System Settings > Trackpad for secondary click and edge behavior.
- **Three-finger tap** mirrors MiddleClick's tap detection (300 ms maximum, 0.05 maximum summed normalized movement), fixed to three fingers. It is off by default because most users prefer a physical three-finger click.

## Conflicting settings

ClickKit reads (never writes) the macOS settings that overlap with its gestures:

| macOS setting | Where | Conflicts with | When ClickKit warns |
| --- | --- | --- | --- |
| **Use three finger drag** (`TrackpadThreeFingerDrag`) | Accessibility > Pointer Control > Trackpad Options… > Dragging style | Three-finger middle click | Three-finger middle click is on |
| **Look up & data detectors: Tap with three fingers** (`TrackpadThreeFingerTapGesture`) | Trackpad > More Gestures | Three-finger tap | Three-finger middle click and Three-finger tap are both on |
| **Magic Mouse Secondary click** (`MouseButtonMode` not `OneButton`) | Mouse | Two-finger right click | Two-finger right click is on |

How the prompt works:

- When Accessibility access is granted and a relevant conflict exists, ClickKit shows a native alert explaining each conflict and where to fix it. **Open System Settings** opens the closest settings pane; **Later** dismisses the alert for now.
- The alert is shown once per combination of conflicts. While any conflict remains, **Resolve Conflicting Settings…** stays visible at the top of the menu and reopens the alert.
- Enabling a ClickKit option that creates a new conflict (for example turning on Three-finger tap while Look up & data detectors is set to Tap with three fingers) prompts immediately.
- When the conflicts are resolved, the dismissal is cleared, so if one is turned back on later the alert appears again.
- On the original install Mac all three settings are already off/native (`TrackpadThreeFingerDrag = 0`, `TrackpadThreeFingerTapGesture = 0`, `MouseButtonMode = OneButton`), so no alert appears.

## How it works

- **Device detection:** at startup ClickKit matches each `MultitouchSupport.framework` device to its IOKit `AppleMultitouchDevice` description. A Magic Mouse touch surface is taller than it is wide; trackpads are wider than tall. Each frame is then handled per device, so Magic Mouse and trackpad behavior never mix.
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
- **Quiet:** no Dock icon, no windows, no network, no telemetry. Just a menu bar icon.

## Requirements

- macOS 13 or later (built and tested on macOS 27.3, arm64).
- A Magic Mouse and/or trackpad.
  - For the Magic Mouse, turn **off** `System Settings > Mouse > Secondary click` so the right side no longer acts as right click; two-finger click is handled by ClickKit instead. ClickKit will also offer to point you there on first run if it is on.
  - Trackpad right click is left to System Settings > Trackpad > Secondary click.
- Accessibility permission. On macOS 27 this lives under **Privacy & Security > System & App Protection Override**: click **+**, choose `ClickKit`, select the capabilities, and authenticate. The app is signed with the local Apple Development identity so the grant normally survives rebuilds. Click **Grant Accessibility Access…** in the ClickKit menu to jump there.
- Make sure BetterTouchTool and MiddleClick are not also converting the same gestures. Both were removed on the original install Mac.

## Build and install

```sh
./build.sh
ditto build/ClickKit.app /Applications/ClickKit.app
open /Applications/ClickKit.app
```

`build.sh` signs with the first `Apple Development` identity in your keychain. Override with `CODESIGN_IDENTITY="..." ./build.sh` if needed. If no identity is found it falls back to ad-hoc signing, in which case Accessibility permission may need to be re-granted after every rebuild.

To rebuild after changing the source:

```sh
./build.sh
pkill -x ClickKit
ditto build/ClickKit.app /Applications/ClickKit.app
open /Applications/ClickKit.app
```

## Using it

- Click the menu bar icon to open the menu; click a checkmark item to toggle it.
- **Two-finger right click**, **Three-finger middle click**, and **Three-finger tap** control the gestures independently (tap is off by default and only enabled while middle click is on).
- **Ignore Magic Mouse edge fingers** turns the Magic Mouse edge safe area on or off.
- **Resolve Conflicting Settings…** appears while a conflicting macOS setting is detected.
- **Launch at login** registers ClickKit to start automatically when you log in.
- **Quit ClickKit** exits the app.
- Re-opening ClickKit from Finder or Spotlight while it is already running shows the menu.

### Advanced default

The Magic Mouse edge band width is read when the app launches. Quit and reopen ClickKit after changing it.

```sh
# Outer fraction of the Magic Mouse touch surface ignored as the edge safe area on each side
# Default 0.05; clamped to 0...0.25
defaults write com.yashwanth.clickkit edgeMargin -float 0.05
```

The menu toggles are persisted under `com.yashwanth.clickkit` as `rightClickEnabled`, `middleClickEnabled`, `threeFingerTapEnabled`, and `edgeSafeAreaEnabled`.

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

- `Sources/main.swift` - entry point
- `Sources/AppDelegate.swift` - menu bar item, checkmark toggles, conflict alert, actions
- `Sources/Config.swift` - thread-safe preferences (gesture toggles, edge safe area)
- `Sources/Conflicts.swift` - reads macOS settings and reports conflicting gestures
- `Sources/Engine.swift` - lifecycle, wake/device/session notifications, self-healing restarts
- `Sources/TouchMonitor.swift` - registers MultitouchSupport devices per kind; tracks finger counts, Magic Mouse edge filtering, and optional three-finger tap
- `Sources/ClickTap.swift` - event tap; rewrites Magic Mouse two-finger clicks and three-finger clicks in place
- `Sources/Multitouch.swift` - minimal shims and touch layout for the private framework
- `Sources/SystemPermissions.swift`, `Sources/AccessibilityMonitor.swift` - Accessibility trust check and settings URL
- `Sources/Log.swift` - stderr logger
- `Resources/Info.plist` - agent app (`LSUIElement`) bundle metadata
- `build.sh` - compiles, assembles and signs the app bundle into `build/`
- `LICENSE` - GNU General Public License v3.0

## Credits and license

- Middle-click recognition, touch-frame tracking, tap gesture logic, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors.
- MiddleClick is licensed under the GNU General Public License v3.0. Because this project incorporates adapted code from it, this project is also licensed under **GPL-3.0**; see `LICENSE`.
- The two-finger right-click feature, Magic Mouse-only edge safe area, device classification, conflict detection, lifecycle/self-healing code, and menu were written for this project.

## Uninstall

```sh
pkill -x ClickKit
rm -rf /Applications/ClickKit.app
defaults delete com.yashwanth.clickkit
```

Then remove it under **System Settings > General > Login Items & Extensions** (if still listed) and in **Privacy & Security > System & App Protection Override**. To reset the permission from a terminal:

```sh
tccutil reset Accessibility com.yashwanth.clickkit
```
