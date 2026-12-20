# TwoFingerRightClick

A tiny macOS menu bar utility for Magic Mouse and trackpad gestures:

- **Two-finger click = right click**
- **Three-finger click = middle click** (configurable to 3, 4, or 5 fingers)
- Optional **three-finger tap = middle click** (tap-to-click emulation)

It is a small, purpose-built replacement for a BetterTouchTool two-finger gesture plus MiddleClick. Only one app, one menu bar icon, one Accessibility permission.

The middle-click behavior and tap-to-click logic are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) (GPL-3.0). See [Credits and license](#credits-and-license).

## Gestures

| Fingers on surface | Click | Tap (if Tap to Click is on) |
| --- | --- | --- |
| 1 | Normal left click | Normal system behavior |
| 2 | Right click | Nothing (reserved for right click) |
| 3 (default middle-click setting) | Middle click | Middle click |
| 4 or 5 (if selected in the menu) | Middle click | Middle click |

- Two fingers always means right click. Middle click uses the configured finger count (3 by default) and can be set to 3, 4, or 5 in the menu, so the two gestures never overlap.
- **Edge safe area (on by default):** fingers resting in the outer 5% band of the touch surface on any side are ignored when counting fingers. A finger resting along the right edge no longer turns a single-finger click into a two-finger right click, and it does not break a two- or three-finger click either. Calibrated on a Magic Mouse where a resting edge finger sits at x≈0.99 while deliberate fingers stay between x≈0.15 and x≈0.91. Toggle it with **Ignore Edge Fingers** in the menu.
- "Allow More Fingers" makes middle click trigger with the configured count or more (for example 3+ fingers).
- "Ignore `<App>`" disables middle click (physical click conversion and tap emulation) in the currently focused app, for example Finder when you use three-finger drag there. Right click still works.
- "Pause" disables both right-click and middle-click conversion and tap emulation; clicks pass through normally.

## How it works

- **Finger count** comes from the Magic Mouse / trackpad touch surface through Apple's private `MultitouchSupport.framework`, the same source MiddleClick uses. Only the finger count, and while tap-to-click is on the summed normalized touch positions for the current tap gesture, are processed transiently in memory. Nothing is stored, logged, or sent anywhere.
- **Physical clicks** are handled by a `CGEvent` tap at the HID level. When it receives a mouse-down and exactly two active fingers are on the surface, it rewrites that same event in place from `leftMouseDown` to `rightMouseDown` (and the matching drag/up events). With the configured middle-click finger count it rewrites left or right clicks to `otherMouseDown` with button number 2 (middle button), matching MiddleClick's technique. Active fingers are the touches inside the edge safe area (see above). No polling, no extra click, no synthetic click: the event is converted before any app sees it, so added latency is effectively zero.
- **Tap-to-click** (off by default) tracks the touch start and end positions and, when a tap within the configured time/distance thresholds finishes, posts a middle click at the pointer location, like MiddleClick does.
- **Self-healing:**
  - revives the event tap immediately if macOS disables it (`tapDisabledByTimeout`)
  - re-registers touch devices when an `AppleMultitouchDevice` attaches (for example Magic Mouse reconnects) and after sleep/wake
  - stops listeners when the user session resigns active and restarts them when it becomes active again
  - keeps App Nap from throttling its run loop sources, without preventing system sleep
- **Quiet:** no Dock icon, no windows, no network, no telemetry. Just a menu bar icon.

## Requirements

- macOS 13 or later (built and tested on macOS 27.3, arm64).
- A Magic Mouse and/or trackpad.
  - For the Magic Mouse, turn **off** `System Settings > Mouse > Secondary click` so the right side no longer acts as right click; two-finger click is handled by this app instead. (On the original install Mac this is already off: `MouseButtonMode = OneButton`.)
  - The system's own two-finger trackpad right click is left untouched; native right clicks pass straight through.
- Accessibility permission. On macOS 27 this lives under **Privacy & Security > System & App Protection Override**: click **+**, choose `TwoFingerRightClick`, select the capabilities, and authenticate. The app is signed with the local Apple Development identity so the grant normally survives rebuilds.
- If BetterTouchTool still has a two-finger right-click trigger, remove or disable it. If you migrated from MiddleClick, uninstall MiddleClick and remove it from Login Items so both apps do not convert three-finger clicks simultaneously.

## Build and install

```sh
./build.sh
ditto build/TwoFingerRightClick.app /Applications/TwoFingerRightClick.app
open /Applications/TwoFingerRightClick.app
```

`build.sh` signs with the first `Apple Development` identity in your keychain. Override with `CODESIGN_IDENTITY="..." ./build.sh` if needed. If no identity is found it falls back to ad-hoc signing, in which case Accessibility permission may need to be re-granted after every rebuild.

To rebuild after changing the source:

```sh
./build.sh
pkill -x TwoFingerRightClick
ditto build/TwoFingerRightClick.app /Applications/TwoFingerRightClick.app
open /Applications/TwoFingerRightClick.app
```

## Using it

The menu bar icon (`computermouse`) opens:

- a status line: `2 fingers = right click · 3 fingers = middle click` (adjusts to the configured finger count), `Paused: clicks act normally`, or `Accessibility permission needed`
- **Grant Accessibility Permission...** (only shown until granted)
- **Middle Click** submenu:
  - **3 Fingers / 4 Fingers / 5 Fingers**
  - **Allow More Fingers**
- **Tap to Click (3 Fingers)** - toggles three-finger tap emulation for the current middle-click finger count
- **Ignore Edge Fingers** - toggles the edge safe area that ignores fingers resting in the outer border band (on by default)
- **Ignore `<Focused App>`** - toggles ignoring the frontmost app for middle click
- **Pause / Resume** - temporarily makes clicks act normally
- **Launch at Login** (enabled for this install)
- **Restart Listeners** - manual self-heal, useful after changing permissions
- **Quit TwoFingerRightClick**

Changes made in the menu take effect immediately for clicks and taps. If the status still says permission is needed right after granting it, click **Restart Listeners** or quit and reopen the app.

### Advanced defaults

These are read when the app launches. Quit and reopen the app after changing them.

```sh
# How far the fingers may move during a tap, in summed normalized units (default 0.05)
defaults write com.yashwanth.TwoFingerRightClick maxDistanceDelta -float 0.03

# Maximum tap duration in milliseconds (default 300)
defaults write com.yashwanth.TwoFingerRightClick maxTimeDelta -float 150

# Outer fraction of the touch surface ignored as the edge safe area on each side (default 0.05, clamped to 0...0.25)
defaults write com.yashwanth.TwoFingerRightClick edgeMargin -float 0.05

# Persisted equivalents of the menu settings
defaults write com.yashwanth.TwoFingerRightClick edgeSafeAreaEnabled -bool true
defaults write com.yashwanth.TwoFingerRightClick middleClickFingers -int 4
defaults write com.yashwanth.TwoFingerRightClick allowMoreFingers -bool true
defaults write com.yashwanth.TwoFingerRightClick tapToClick -bool true
```

`tapToClick` defaults to the system tap-to-click setting (`Clicking` in `com.apple.driver.AppleBluetoothMultitouch.trackpad`) when it has never been set, matching MiddleClick. It is off on the original install Mac.

## Debugging

Run the binary with `TFRC_DEBUG=1` to print finger-count changes (`fingers: 2 active: 1` shows raw and edge-filtered counts), tap start/stop, click conversions, and emulated taps to stderr:

```sh
TFRC_DEBUG=1 /Applications/TwoFingerRightClick.app/Contents/MacOS/TwoFingerRightClick
```

Or launch through `open` and capture stderr to a file:

```sh
open -n /Applications/TwoFingerRightClick.app --env TFRC_DEBUG=1 \
  --stdout /tmp/tfrc.log --stderr /tmp/tfrc.log
```

Example lines: `converted left click -> right click`, `converted left click -> middle click`, `emulated middle click (3-finger tap)`. When launched normally from Finder / `open`, output is discarded. Note that launching from a terminal can inherit the terminal's trust; check the menu bar status to confirm the app's own standalone state.

## Files

- `Sources/main.swift` - entry point
- `Sources/AppDelegate.swift` - menu bar item, menu, and actions
- `Sources/Config.swift` - thread-safe preferences (middle-click fingers, tap-to-click, edge safe area, ignored apps, pause)
- `Sources/Engine.swift` - lifecycle, wake/device/session/focus notifications, self-healing restarts
- `Sources/TouchMonitor.swift` - registers MultitouchSupport devices; tracks finger count and tap-to-click emulation
- `Sources/ClickTap.swift` - event tap; rewrites left clicks to right or middle clicks in place
- `Sources/Multitouch.swift` - minimal shims and touch layout for the private framework
- `Sources/SystemPermissions.swift`, `Sources/AccessibilityMonitor.swift` - Accessibility trust check, system tap-to-click default, settings URL
- `Sources/Log.swift` - stderr logger
- `Resources/Info.plist` - agent app (`LSUIElement`) bundle metadata
- `build.sh` - compiles, assembles and signs the app bundle into `build/`
- `LICENSE` - GNU General Public License v3.0

## Credits and license

- Middle-click behavior, touch-frame tracking, tap-to-click logic, ignored-app handling, and configurable finger count are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors.
- MiddleClick is licensed under the GNU General Public License v3.0. Because this project incorporates adapted code from it, this project is also licensed under **GPL-3.0**; see `LICENSE`.
- The two-finger right-click feature, unified single tap, lifecycle/self-healing code, and menu were written for this project.

## Uninstall

```sh
pkill -x TwoFingerRightClick
rm -rf /Applications/TwoFingerRightClick.app
defaults delete com.yashwanth.TwoFingerRightClick
```

Then remove it under **System Settings > General > Login Items & Extensions** (if still listed) and in **Privacy & Security > System & App Protection Override**. To reset the permission from a terminal:

```sh
tccutil reset Accessibility com.yashwanth.TwoFingerRightClick
```
