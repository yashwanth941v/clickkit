# TwoFingerRightClick

A tiny macOS menu bar utility that turns a **two-finger click** on a Magic Mouse (or trackpad) into a **right click**. It replaces a single BetterTouchTool gesture with a small, purpose-built app.

Three-finger clicks are left completely alone, so MiddleClick keeps doing its middle click.

## How it works

- **Finger count** comes from the Magic Mouse / trackpad touch surface through Apple's private `MultitouchSupport.framework` — the same source MiddleClick uses. Only the number of fingers is read; touch positions are never inspected, stored, or logged.
- **The click** is handled by a `CGEvent` tap at the HID level. When the tap receives a left mouse-down and exactly two fingers are on the surface, it rewrites that same event in place from `leftMouseDown` to `rightMouseDown` (and the matching up/drag events). No polling, no extra click, no synthetic click: the event is converted before any app sees it, so added latency is effectively zero.
- **Exactly two fingers** is required. With one finger the click passes through as a left click; with three fingers it passes through for MiddleClick.
- **Self-healing:**
  - revives the event tap immediately if macOS disables it (`tapDisabledByTimeout`)
  - re-registers touch devices when an `AppleMultitouchDevice` attaches (e.g. Magic Mouse reconnects) and after sleep/wake
  - stops listeners when the user session resigns active and restarts them when it becomes active again
  - keeps App Nap from throttling its run loop sources, without preventing system sleep
- **Quiet:** no Dock icon, no windows, no network, no telemetry. Just a menu bar icon.

## Requirements

- macOS 13 or later (built and tested on macOS 27.3, arm64).
- A Magic Mouse and/or trackpad. For the trackpad, the system's own two-finger secondary click already works and this app leaves native right-clicks alone. For the Magic Mouse, turn **off** `System Settings > Mouse > Secondary click` so the right side no longer acts as right click (on this Mac it is already off: `MouseButtonMode = OneButton`).
- Accessibility permission. On macOS 27 this lives under **Privacy & Security > System & App Protection Override**: click **+**, choose `TwoFingerRightClick`, select the capabilities, and authenticate. The app is signed with the local Apple Development identity so the grant survives rebuilds.
- If BetterTouchTool still has a two-finger right-click trigger, remove/disable it. If that was the only thing you used BTT for, quit it.

## Build & install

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

The menu bar icon (`computermouse`) has:

- a status line: `Two-finger click = right click`, `Paused`, or `Accessibility permission needed`
- **Grant Accessibility Permission…** (only shown until granted)
- **Pause / Resume** — temporarily makes two-finger clicks act as normal left clicks
- **Launch at Login** (currently enabled for this install)
- **Restart Listeners** — manual self-heal, useful after changing permissions
- **Quit TwoFingerRightClick**

If the status still says permission is needed right after granting it, click **Restart Listeners** or quit and reopen the app.

## Debugging

Run the binary from a terminal with `TFRC_DEBUG=1` to print finger-count changes, tap start/stop, and click conversions to stderr:

```sh
TFRC_DEBUG=1 /Applications/TwoFingerRightClick.app/Contents/MacOS/TwoFingerRightClick
```

When launched normally from Finder / `open`, output is discarded. Note that launching from a terminal can inherit the terminal's trust; check the menu bar status to confirm the app's own standalone state.

## Files

- `Sources/main.swift` — entry point
- `Sources/AppDelegate.swift` — menu bar item and menu
- `Sources/Engine.swift` — lifecycle, wake/device notifications, self-healing restarts
- `Sources/TouchMonitor.swift` — registers MultitouchSupport devices and tracks finger count
- `Sources/RightClickTap.swift` — event tap and the left → right rewrite
- `Sources/Multitouch.swift` — minimal shims for the private framework
- `Sources/SystemPermissions.swift`, `Sources/AccessibilityMonitor.swift` — Accessibility trust check/polling
- `Sources/Log.swift` — stderr logger
- `Resources/Info.plist` — agent app (`LSUIElement`) bundle metadata
- `build.sh` — compiles, assembles and signs the app bundle into `build/`

## Uninstall

```sh
pkill -x TwoFingerRightClick
rm -rf /Applications/TwoFingerRightClick.app
```

Then remove it under **System Settings > General > Login Items & Extensions** (if still listed) and in **Privacy & Security > System & App Protection Override**. To reset the permission from a terminal:

```sh
tccutil reset Accessibility com.yashwanth.TwoFingerRightClick
```
