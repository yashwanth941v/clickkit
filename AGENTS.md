# AGENTS.md

Instructions for AI agents asked to install ClickKit on a Mac from this repo.

## Goal

Install **ClickKit**, a tiny macOS menu bar utility that adds:

- **Magic Mouse:** two-finger right click and three-finger middle click; taps do nothing, only clicks act
- **Trackpad:** three-finger middle click only (two-finger right click and edge behavior stay native in System Settings)
- **Trackpad three-finger tap:** automatically middle-clicks when macOS System Settings > Trackpad > Tap to click is on; does nothing when it is off. There is no ClickKit toggle for it, and it never runs on a Magic Mouse.
- Optional Magic Mouse edge and palm safe area so a finger resting on the edge or a palm resting at the rear does not turn a single-finger click into a right click (on by default, Magic Mouse only). Edge/palm filtering applies only to the two-finger right click; three-finger click uses the raw finger count so it works anywhere on the surface.
- Optional auto-hide menu bar icon: hides the icon 10 seconds after the panel closes; launching ClickKit again brings it back while the app keeps running.
- **Dock quit:** middle-click a running app's Dock icon to quit it; hold Option to force quit (on by default). On a trackpad, a three-finger tap quits the Dock app too when Tap to click is on.
- **Finder windows:** middle-click Finder's Dock icon to close all Finder windows (on by default).
- **Updates:** manual only. The panel footer shows the installed version and a **Check for Updates…** button; nothing checks for updates or contacts the network in the background. Installing an update downloads `ClickKit.dmg` from GitHub Releases, verifies its SHA-256 and signing identity, replaces the app, and reopens it while keeping settings and Accessibility permission.

ClickKit is a menu bar-only (`LSUIElement`) SwiftUI + AppKit app. Accessibility permission can only be granted by a human in System Settings; everything else is scriptable.

## Supported environment

- macOS 14 or newer (tested on macOS 27.3 arm64; release DMG is universal arm64 + x86_64).
- Prebuilt DMG: no Xcode Command Line Tools or `git` needed.
- Source install: Xcode Command Line Tools (`swiftc`, `codesign`, `xcrun`, `python3`); full Xcode optional for the Icon Composer Liquid Glass icon via `actool`.
- A logged-in GUI session for the menu bar, System Settings prompts, and Accessibility grant.

## Agent install procedure

### 1. Prefer the prebuilt DMG

Download the latest release from:

`https://github.com/yashwanth941v/clickkit/releases/latest/download/ClickKit.dmg`

```sh
TMP="$(mktemp -d)"
DMG="$TMP/ClickKit.dmg"
curl -fL https://github.com/yashwanth941v/clickkit/releases/latest/download/ClickKit.dmg -o "$DMG"

MOUNT="$TMP/mount"
mkdir -p "$MOUNT"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$DMG" >/dev/null

if [ -w /Applications ]; then APP_DIR="/Applications"; else APP_DIR="$HOME/Applications"; mkdir -p "$APP_DIR"; fi
APP="$APP_DIR/ClickKit.app"

pkill -x ClickKit >/dev/null 2>&1 || true
sleep 0.5
rm -rf "$APP"
ditto "$MOUNT/ClickKit.app" "$APP"

hdiutil detach "$MOUNT" >/dev/null
rm -rf "$TMP"
open "$APP"
```

**Gatekeeper / Open Anyway:** ClickKit is not notarized. Release builds are signed with the free, self-signed **ClickKit Code Signing** certificate (or Developer ID Application when available), so macOS may still warn that it cannot verify the developer. Do not strip quarantine, bypass Gatekeeper, or alter security settings on the user's behalf. Explain to the user that ClickKit is built from the public source in this repo under GPL-3.0 and published on GitHub Releases, so the warning only means Apple has not notarized this build yet. Ask them to allow it:

1. Move ClickKit to Applications first (the steps above do that).
2. Open ClickKit, click **Done** if macOS blocks it.
3. Open **System Settings > Privacy & Security**, click **Open Anyway**, and authenticate.

If the app opens without a warning, continue. Once installed, proceed to **Human-only step: Accessibility permission** below.

### 2. Or build from source (only if needed or requested)

Use this if the DMG is unavailable, the user asks for a source build, or the prebuilt app will not run.

**Ask before installing developer tools.** Check first:

```sh
uname -s
sw_vers -productVersion
xcode-select -p
command -v swiftc codesign python3
```

If `xcode-select -p` or `swiftc` fails, do **not** run `xcode-select --install` on your own. Ask the user first, for example:

> Building ClickKit from source needs Xcode Command Line Tools. May I install them? macOS will show an installer dialog you need to approve. Alternatively I can install the prebuilt DMG instead.

Only after the user explicitly agrees, run `xcode-select --install`, tell them to approve the system dialog, and wait until the tools exist. If they decline, use the DMG path or stop.

Then get the repo and install:

```sh
mkdir -p "$HOME/Developer"
if [ -d "$HOME/Developer/clickkit/.git" ]; then
  git -C "$HOME/Developer/clickkit" pull --ff-only
else
  git clone https://github.com/yashwanth941v/clickkit.git "$HOME/Developer/clickkit"
fi
cd "$HOME/Developer/clickkit"
./install.sh
```

`install.sh` is non-interactive, idempotent, and safe to re-run. It builds `ClickKit.app`, stops any running copy, installs to `/Applications/ClickKit.app` (or `~/Applications/ClickKit.app` if `/Applications` is not writable), launches it, and opens the Accessibility settings pane. Pass `--no-open-settings` if the user does not want System Settings opened automatically.

## Human-only step: Accessibility permission

Tell the user to enable ClickKit:

- **macOS 26/27:** System Settings > Privacy & Security > System & App Protection Override > add **ClickKit** with `+`, enable it, authenticate.
- **macOS 14/15:** System Settings > Privacy & Security > Accessibility > enable **ClickKit**, authenticate.

ClickKit's panel also has an **Open System Settings…** button until access is granted. The app polls for permission and starts working automatically; no relaunch is needed.

Poll the status file until `"accessibilityGranted": true`:

```sh
cat "$HOME/Library/Application Support/ClickKit/status.json"
```

Never claim permission was granted until that field is `true`. Do not attempt to edit TCC databases or grant Accessibility by script.

## Conflicts (only if reported)

ClickKit reads (never writes) macOS preferences and reports conflicts in `status.json` under `"conflicts"` and in the app's **Conflicting settings** callout/alert:

| Conflict id | macOS setting | What the user should do |
| --- | --- | --- |
| `threeFingerDrag` | Accessibility > Pointer Control > Trackpad Options… > Dragging style: Three Finger Drag | Turn it off / pick another dragging style in System Settings, or turn off **Three-finger middle click** in ClickKit |
| `threeFingerTapLookUp` | Trackpad > More Gestures > Look up & data detectors: Tap with three fingers | Set it to **Tap with one finger** or **Off**, or turn off **Tap to click** in System Settings > Trackpad (this conflict only appears while Tap to click is on) |
| `magicMouseSecondaryClick` | Mouse > Secondary click | Turn **Secondary click** off in System Settings, or turn off **Two-finger right click (Magic Mouse)** in ClickKit |

Only the user can change these in System Settings. The app's alert has an **Open System Settings** button for them. Re-check status after they change settings. `./verify.sh` fails while any conflict remains.

## Optional preferences

The user can toggle these in ClickKit's panel (defaults in parentheses):

- **Mouse & Trackpad:** Two-finger right click (Magic Mouse), Three-finger middle click, Ignore Magic Mouse edge and palm fingers (on). Trackpad three-finger tap is automatic and has no ClickKit toggle: it follows macOS System Settings > Trackpad > Tap to click (read, never written by ClickKit).
- **Dock:** Middle-click Dock icon to quit (on), Hold Option to force quit (on), Middle-click Finder Dock icon to close all windows (on)
- **Below the Dock section (no heading):** Auto-hide menu bar icon (off; hides the icon 10 s after closing the panel and launching ClickKit again reveals it while the engine keeps running), Launch at login (off unless already registered; a human click in the panel is the simplest way; do not silently add login items)
- **Panel footer:** installed version, **Check for Updates…** (manual only; no background update checks and no automatic network requests), and **Quit ClickKit**

For headless changes, preferences live under `com.yashwanth.clickkit`:

```sh
defaults write com.yashwanth.clickkit autoHideMenuBarIcon -bool true
defaults write com.yashwanth.clickkit edgeSafeAreaEnabled -bool false
defaults write com.yashwanth.clickkit dockQuitEnabled -bool true
defaults write com.yashwanth.clickkit dockForceQuitEnabled -bool true
defaults write com.yashwanth.clickkit closeFinderWindowsOnMiddleClick -bool true
```

The app reads toggle changes in the panel immediately; `edgeMargin` (default `0.05`, clamped `0...0.25`, Magic Mouse only) and `palmMargin` (default `0.45`, clamped `0...0.6`, rear palm-rest band, Magic Mouse only) are read at launch. Quit and reopen ClickKit after editing defaults directly, for example `pkill -x ClickKit && open /Applications/ClickKit.app`.

## Verify

If you have the repo checkout and tools, run:

```sh
./verify.sh
```

It must exit 0. Checks: app installed, signature valid, bundle id/version, running process, status file present, Accessibility granted, no conflicting settings. `verify.sh` also prints gesture toggles, auto-hide state, and launch-at-login state.

For a DMG-only install without the repo/tools, verify manually:

```sh
pgrep -x ClickKit
ls -l "/Applications/ClickKit.app/Contents/MacOS/ClickKit" 2>/dev/null || ls -l "$HOME/Applications/ClickKit.app/Contents/MacOS/ClickKit"
STATUS="$HOME/Library/Application Support/ClickKit/status.json"
cat "$STATUS"
/usr/bin/plutil -extract accessibilityGranted raw -o - "$STATUS"
/usr/bin/plutil -extract conflicts json -o - "$STATUS"
```

`accessibilityGranted` must be `true` and `conflicts` must be `[]`.

## Physical smoke test (ask the user)

An agent cannot synthesize MultitouchSupport finger gestures. Ask the user to try:

- Magic Mouse: one-finger click = left click, two-finger click = right click, three-finger click = middle click. A three-finger tap does nothing.
- Trackpad: two-finger click stays native; three-finger click = middle click. With System Settings > Trackpad > Tap to click on, three-finger tap = middle click; with Tap to click off, three-finger tap does nothing.
- Dock: open a disposable app, then middle-click its Dock icon; it quits. Hold Option while middle-clicking to force quit. On a trackpad, three-finger tap quits a Dock icon too when Tap to click is on.
- Finder: with a Finder window open, middle-click Finder's own Dock icon (only when Middle-click Finder Dock icon to close all windows is on, which is the default). All Finder windows close, Finder stays running with its Dock dot, and middle-clicking Finder's Dock icon never quits Finder. Middle-clicking inside a Finder window should behave as a normal middle click and must not close windows.
- If Auto-hide menu bar icon is on: open the panel, close it, wait 10 s (icon hides), run `open -a ClickKit` or launch the app again (icon returns), and confirm gestures still work while hidden.

## Status file

`~/Library/Application Support/ClickKit/status.json` is written by the app only when state changes. Example:

```json
{
  "accessibilityGranted": true,
  "autoHideMenuBarIcon": false,
  "build": "16",
  "bundleIdentifier": "com.yashwanth.clickkit",
  "closeFinderWindowsOnMiddleClick": true,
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
  "version": "2.4.0"
}
```

`threeFingerTapEnabled` in the status file is derived, not a ClickKit preference: it is `true` when the system trackpad **Tap to click** preference is on. Trackpad three-finger tap also requires `middleClickEnabled` to actually act.

## Useful commands

- Rebuild and reinstall from source: `./install.sh --no-open-settings`
- Verify from source: `./verify.sh`
- Check for an app update: user clicks **Check for Updates…** in the panel (manual only; or download the latest DMG from GitHub Releases)
- Publish a release (maintainer): `./release.sh patch|minor|major` (or `./release.sh X.Y.Z`); signs with Developer ID if present, otherwise the self-signed **ClickKit Code Signing** certificate, uploads `ClickKit.dmg` and `ClickKit.dmg.sha256`
- Open the settings pane: `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"`
- Stop: `pkill -x ClickKit`
- Start / reveal hidden icon: `open -a /Applications/ClickKit.app`
- Debug logs (stderr): `CLICKKIT_DEBUG=1 /Applications/ClickKit.app/Contents/MacOS/ClickKit` or `open -n /Applications/ClickKit.app --env CLICKKIT_DEBUG=1 --stdout /tmp/clickkit.log --stderr /tmp/clickkit.log`
- Uninstall: `./uninstall.sh`

## Files

- `install.sh` - build + install + launch + open permission pane
- `verify.sh` - automated checks and status report
- `uninstall.sh` - remove app, preferences, status file, login item, TCC entry
- `release.sh` - bump version + build/checksum DMG + commit/tag/push + publish GitHub release in one command
- `build.sh` - compile Swift sources, compile Icon Composer icon (or fallback `.icns`), sign with Developer ID > ClickKit Code Signing > Apple Development > ad-hoc
- `make-dmg.sh` - build universal DMG; Developer ID + `NOTARY_PROFILE` signs/notarizes when available, otherwise self-signed ClickKit Code Signing
- `Sources/` - SwiftUI menu bar app (`ClickKitApp`, `ClickKitPanel`, `ClickKitModel`), engine/taps/touch/config/conflict detection, `DockQuit.swift` (Dock-tile middle-click quit / Finder Dock-tile close all), and `UpdateController.swift` (manual GitHub Releases update check and verified in-place installer)
- `Resources/AppIcon.icon` - Icon Composer document (`cursorarrow` SF Symbol glass glyph on slate, nudged slightly right for optical alignment; white arrow in light, dark, and tinted appearances)
- `Resources/AppIcon.icns` - checked-in fallback icon for Command Line Tools-only builds
- `Resources/Info.plist` - bundle metadata

## Failure handling

- `xcode-select -p` fails or `swiftc` missing: do not install tools silently. Ask the user first (or switch to the DMG); after explicit approval run `xcode-select --install` and wait for them to approve the system dialog.
- Gatekeeper blocks the downloaded DMG app: explain that ClickKit is built from this public repo and not notarized yet; guide the user to move it to Applications, open it, click Done, then **System Settings > Privacy & Security > Open Anyway**.
- `ClickKit.app not found in /Applications or ~/Applications`: use the DMG steps or run `./install.sh` from the repo root.
- `Accessibility permission is not granted yet`: guide the user to System Settings. On macOS 27 it is **System & App Protection Override**, not the old Accessibility list.
- `conflicting macOS settings are enabled`: guide the user through the conflict table above.
- `status file missing`: the app is not running or was not launched from `/Applications/ClickKit.app`; run `open /Applications/ClickKit.app` and retry.
- `code signature invalid`: reinstall with the DMG or `./install.sh`. If the user built locally with ad-hoc signing, re-grant Accessibility after rebuilds.
- `Couldn't check for updates` / HTTP 403 or 429: GitHub's public Releases API is unavailable or rate-limited; tell the user to try again later or download the latest DMG from GitHub Releases. Do not retry in a loop.
- `Couldn't install the update` / checksum or signature error: do not bypass verification. Have the user download the latest DMG manually from GitHub Releases and reinstall with the DMG steps.
- Accessibility permission lost after an update: releases signed with ClickKit Code Signing keep the permission; manual rebuilds signed ad-hoc do not. Reinstall a release build (or sign with ClickKit Code Signing) and have the user re-grant once.
- Icon hidden after enabling Auto-hide: run `open -a /Applications/ClickKit.app` to reveal it; the process stays running.

## Release signing key (maintainer)

- Release builds must be signed with a stable identity: Developer ID Application if available, otherwise the free self-signed **ClickKit Code Signing** certificate in the maintainer's login keychain (10-year validity, no Apple Developer Program fee). `release.sh` refuses to publish without one.
- Never commit or export the private key. If the certificate is lost or rotated, users must re-grant Accessibility once after the first update signed by the new certificate.
- `build.sh` local preference: Developer ID > ClickKit Code Signing > Apple Development > ad-hoc. Local builds signed with Apple Development or ad-hoc are for development only; public releases should be ClickKit Code Signing or Developer ID.

## Do not do

- Do not run `xcode-select --install` or any other system installer without asking the user first and getting explicit approval.
- Do not bypass Gatekeeper, strip quarantine from the downloaded app/DMG, or change security settings; explain the warning and let the user choose **Open Anyway**.
- Do not grant Accessibility by editing TCC databases or copying files into TCC directories; only the user can approve it in System Settings.
- Do not change the user's Trackpad, Mouse, or Accessibility gesture preferences directly; tell them what to turn off and let System Settings do it.
- Do not enable Launch at login behind the user's back.
- Do not delete unrelated apps, preferences, or login items.
- Do not claim the app is working until verification passes (status shows Accessibility granted and no conflicts) and the user confirms the physical gestures.
- Do not add background or automatic update checks; updates are manual via **Check for Updates…** only.
- Do not bypass update checksum or signing-identity verification, or publish ad-hoc releases (they break Accessibility permission across updates).
- Do not remove or rewrite `LICENSE`, `CREDITS.md`, `AGENTS.md`, or the GPL-3.0 credits in `README.md`. ClickKit adapts GPL-3.0 code from MiddleClick and MiddleQuit; any public binary distribution must keep the corresponding source available under GPL-3.0 with those notices intact.
- Use `sudo` only if the user explicitly approves and `/Applications` is not writable (prefer installing to `~/Applications` instead).
