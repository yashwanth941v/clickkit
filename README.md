# ClickKit

A tiny macOS menu bar app that adds two independent Magic Mouse and trackpad gestures:

- **Two-finger right click**
- **Three-finger middle click**

ClickKit was previously called TwoFingerRightClick. It replaces both a BetterTouchTool two-finger gesture and MiddleClick with one small app, one menu bar icon, and one Accessibility permission.

## Menu

The menu bar icon (`computermouse`) opens a short native menu with checkmark toggles:

```
Two-finger right click        ✓
Three-finger middle click     ✓
─────────────────────────────
Ignore edge fingers           ✓
Launch at login               ✓
─────────────────────────────
Quit ClickKit                 ⌘Q
```

- A checkmark means the option is on. Click a toggle to flip it; changes apply immediately.
- The two gestures are independent. Turn either one off if you want normal clicks from that finger count. If both are off the menu bar icon dims.
- **Ignore edge fingers** is the edge safe area, on by default. See below.
- Until Accessibility access is granted, the menu shows a single **Grant Accessibility Access…** item instead of the gesture controls, and the icon is dimmed.

## Gestures

| Fingers on surface | Click | Result |
| --- | --- | --- |
| 1 | Click | Normal left click |
| 2 | Click | Right click |
| 3 | Click | Middle click |

- Right click is always two fingers and middle click is always three fingers; there is no finger-count setting to tweak.
- Two- and three-finger gestures never overlap.
- **Edge safe area (on by default):** fingers resting in the outer 5% band of the touch surface on any side are ignored when counting fingers. A finger resting along the right edge no longer turns a single-finger click into a two-finger right click, and it does not break a two-finger or three-finger click either. Calibrated on a Magic Mouse where a resting edge finger sits at x≈0.99 while deliberate fingers stay between x≈0.15 and x≈0.91. Toggle it with **Ignore edge fingers** in the menu.

## How it works

- **Finger count** comes from the Magic Mouse / trackpad touch surface through Apple's private `MultitouchSupport.framework`, the same source MiddleClick uses. Only the finger count and normalized touch positions (to ignore fingers resting in the outer edge band) are inspected transiently in memory. Nothing is stored, logged, or sent anywhere.
- **Clicks** are handled by a `CGEvent` tap at the HID level. When it receives a mouse-down and exactly two active fingers are on the surface, it rewrites that same event in place from `leftMouseDown` to `rightMouseDown` (and the matching drag/up events). With three active fingers it rewrites left or right clicks to `otherMouseDown` with button number 2 (middle button), using the same technique as MiddleClick. Active fingers are the touches inside the edge safe area. There is no polling, no extra click, and no synthetic click: the event is converted before any app sees it, so added latency is effectively zero.
- **Self-healing:**
  - revives the event tap immediately if macOS disables it (`tapDisabledByTimeout`)
  - re-registers touch devices when an `AppleMultitouchDevice` attaches (for example Magic Mouse reconnects) and after sleep/wake
  - stops listeners when the user session resigns active and restarts them when it becomes active again
  - keeps App Nap from throttling its run loop sources, without preventing system sleep
- **Quiet:** no Dock icon, no windows, no network, no telemetry. Just a menu bar icon.

## Requirements

- macOS 13 or later (built and tested on macOS 27.3, arm64).
- A Magic Mouse and/or trackpad.
  - For the Magic Mouse, turn **off** `System Settings > Mouse > Secondary click` so the right side no longer acts as right click; two-finger click is handled by ClickKit instead. (On the original install Mac this is already off: `MouseButtonMode = OneButton`.)
  - The system's own two-finger trackpad right click is left untouched; native right clicks pass straight through.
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
- **Two-finger right click** and **Three-finger middle click** control the two gestures independently.
- **Ignore edge fingers** turns the edge safe area on or off.
- **Launch at login** registers ClickKit to start automatically when you log in.
- **Quit ClickKit** exits the app.
- Re-opening ClickKit from Finder or Spotlight while it is already running shows the menu.

### Advanced default

The edge band width is read when the app launches. Quit and reopen ClickKit after changing it.

```sh
# Outer fraction of the touch surface ignored as the edge safe area on each side
# Default 0.05; clamped to 0...0.25
defaults write com.yashwanth.clickkit edgeMargin -float 0.05
```

The menu toggles are persisted under `com.yashwanth.clickkit` as `rightClickEnabled`, `middleClickEnabled`, and `edgeSafeAreaEnabled`.

## Debugging

Run the binary with `CLICKKIT_DEBUG=1` to print finger-count changes (`fingers: 2 active: 1` shows raw and edge-filtered counts), listener restarts, and click conversions to stderr:

```sh
CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit
```

Or launch through `open` and capture stderr to a file:

```sh
open -n /Applications/ClickKit.app --env CLICKKIT_DEBUG=1 \
  --stdout /tmp/clickkit.log --stderr /tmp/clickkit.log
```

Example lines: `converted left click -> right click`, `converted left click -> middle click`. When launched normally from Finder / `open`, output is discarded. Note that launching from a terminal can inherit the terminal's trust; check the menu bar icon and menu to confirm the app's own standalone state.

## Files

- `Sources/main.swift` - entry point
- `Sources/AppDelegate.swift` - menu bar item, checkmark toggles, actions
- `Sources/Config.swift` - thread-safe preferences (gesture toggles, edge safe area)
- `Sources/Engine.swift` - lifecycle, wake/device/session notifications, self-healing restarts
- `Sources/TouchMonitor.swift` - registers MultitouchSupport devices; tracks raw and edge-filtered finger counts
- `Sources/ClickTap.swift` - event tap; rewrites left clicks to right or middle clicks in place
- `Sources/Multitouch.swift` - minimal shims and touch layout for the private framework
- `Sources/SystemPermissions.swift`, `Sources/AccessibilityMonitor.swift` - Accessibility trust check and settings URL
- `Sources/Log.swift` - stderr logger
- `Resources/Info.plist` - agent app (`LSUIElement`) bundle metadata
- `build.sh` - compiles, assembles and signs the app bundle into `build/`
- `LICENSE` - GNU General Public License v3.0

## Credits and license

- Middle-click recognition, touch-frame tracking, and the in-place event-rewrite technique are adapted from [MiddleClick](https://github.com/artginzburg/MiddleClick) by Clément Beffa, Alex Galonsky, Carlos E. Hernandez, Pascâl Hartmann, Arthur Ginzburg, and contributors.
- MiddleClick is licensed under the GNU General Public License v3.0. Because this project incorporates adapted code from it, this project is also licensed under **GPL-3.0**; see `LICENSE`.
- The two-finger right-click feature, edge safe area, simplified single tap, lifecycle/self-healing code, and menu were written for this project.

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
