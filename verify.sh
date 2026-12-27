#!/bin/bash
# Verifies ClickKit installation and setup state. Exit 0 means all checks pass.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAIL=0
ok() { echo "ok: $*"; }
warn() { echo "warn: $*"; }
bad() { echo "FAIL: $*" >&2; FAIL=1; }

if [ "$(uname -s)" != "Darwin" ]; then
	bad "ClickKit only supports macOS"
	exit 1
fi

OS_VERSION="$(sw_vers -productVersion)"
OS_MAJOR="${OS_VERSION%%.*}"
if [ "${OS_MAJOR:-0}" -ge 14 ]; then
	ok "macOS $OS_VERSION"
else
	bad "macOS 14 or newer required (found $OS_VERSION)"
fi

APP_PATH=""
if [ -n "${CLICKKIT_APP_DIR:-}" ] && [ -d "${CLICKKIT_APP_DIR}/ClickKit.app" ]; then
	APP_PATH="${CLICKKIT_APP_DIR}/ClickKit.app"
else
	for candidate in "/Applications/ClickKit.app" "$HOME/Applications/ClickKit.app"; do
		if [ -d "$candidate" ]; then
			APP_PATH="$candidate"
			break
		fi
	done
fi

if [ -n "$APP_PATH" ]; then
	ok "ClickKit installed: $APP_PATH"
else
	bad "ClickKit.app not found in /Applications or ~/Applications (run ./install.sh)"
fi

BIN="$APP_PATH/Contents/MacOS/ClickKit"
if [ -n "$APP_PATH" ] && [ -x "$BIN" ]; then
	ok "executable present: $BIN"
else
	bad "ClickKit executable missing or not executable: $BIN"
fi

if [ -n "$APP_PATH" ] && [ -d "$APP_PATH" ]; then
	if codesign --verify --deep --strict "$APP_PATH" >/dev/null 2>&1; then
		ok "code signature valid"
	else
		bad "code signature invalid for $APP_PATH"
	fi

	BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
	VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Contents/Info.plist" 2>/dev/null || true)"
	if [ "$BUNDLE_ID" = "com.yashwanth.clickkit" ]; then
		ok "bundle id com.yashwanth.clickkit (version ${VERSION:-unknown})"
	else
		bad "unexpected bundle id: ${BUNDLE_ID:-missing}"
	fi

	if [ -f "$APP_PATH/Contents/Resources/AppIcon.icns" ]; then
		ok "app icon present"
	else
		warn "AppIcon.icns missing"
	fi
	if [ -f "$APP_PATH/Contents/Resources/Assets.car" ]; then
		ok "Liquid Glass icon assets present (Assets.car)"
	else
		warn "Assets.car missing; using legacy icns only (build with full Xcode for Liquid Glass icon variants)"
	fi
fi

if pgrep -x ClickKit >/dev/null 2>&1; then
	ok "ClickKit is running (pid $(pgrep -x ClickKit | head -1))"
else
	bad "ClickKit is not running (run: open ${APP_PATH:-/Applications/ClickKit.app})"
fi

STATUS="$HOME/Library/Application Support/ClickKit/status.json"
if [ -f "$STATUS" ]; then
	ok "status file: $STATUS"
	if ! command -v python3 >/dev/null 2>&1; then
		bad "python3 not found; cannot parse status.json (install Xcode Command Line Tools)"
	else
		python3 - "$STATUS" "${VERSION:-}" "$(pgrep -x ClickKit || true)" <<'PY'
import json
import sys

path = sys.argv[1]
try:
    with open(path, "r", encoding="utf-8") as handle:
        data = json.load(handle)
except Exception as error:
    print(f"FAIL: cannot read status file: {error}")
    raise SystemExit(1)

def emit(prefix, message):
    print(f"{prefix}: {message}")

failed = False

if data.get("version") != sys.argv[2] or str(data.get("pid")) not in sys.argv[3].split():
    emit("FAIL", "Status does not match the installed version and running process. Reopen ClickKit and retry.")
    raise SystemExit(1)

if data.get("accessibilityGranted") is True:
    emit("ok", "Accessibility permission granted")
else:
    emit("FAIL", "Accessibility permission is not granted yet. Enable ClickKit in System Settings (macOS 26/27: Privacy & Security > System & App Protection Override; macOS 14/15: Privacy & Security > Accessibility), then run ./verify.sh again.")
    failed = True

conflicts = data.get("conflicts") or []
if conflicts:
    names = ", ".join(conflicts)
    emit("FAIL", f"conflicting macOS settings are enabled: {names}. Turn them off in System Settings or review the prompt in ClickKit, then run ./verify.sh again.")
    failed = True
else:
    emit("ok", "No conflicting macOS gesture settings detected")

emit("info", "Two-finger right click: " + ("on" if data.get("rightClickEnabled") else "off"))
emit("info", "Three-finger middle click: " + ("on" if data.get("middleClickEnabled") else "off"))
emit("info", "Three-finger tap = middle click (trackpad only, follows macOS Tap to click): " + ("on" if data.get("threeFingerTapEnabled") else "off"))
emit("info", "Ignore Magic Mouse edge and palm fingers: " + ("on" if data.get("edgeSafeAreaEnabled") else "off"))
emit("info", "Quit apps from the Dock: " + ("on" if data.get("dockQuitEnabled") else "off") + (" (Option = force quit)" if data.get("dockForceQuitEnabled") else ""))
emit("info", "Close Finder windows from Finder Dock icon: " + ("on" if data.get("closeFinderWindowsOnMiddleClick") else "off"))
emit("info", "Auto-hide menu bar icon: " + ("on" if data.get("autoHideMenuBarIcon") else "off"))
emit("info", "Launch at login: " + ("on" if data.get("launchAtLogin") else "off"))
emit("info", "Menu bar icon currently visible: " + ("yes" if data.get("iconVisible") else "hidden (launch ClickKit again to reveal it)"))

raise SystemExit(1 if failed else 0)
PY
		if [ $? -ne 0 ]; then
			FAIL=1
		fi
	fi
else
	bad "status file missing: $STATUS (ClickKit may not be running or not launched yet)"
fi

if [ "$FAIL" -eq 0 ]; then
	echo "ClickKit verification passed."
else
	echo "ClickKit verification found issues that need attention." >&2
fi
exit "$FAIL"
