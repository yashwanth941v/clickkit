#!/bin/bash
# Builds, installs, and launches ClickKit for the current user.
# Safe to re-run. Requires macOS 14+ and Xcode Command Line Tools.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

OPEN_SETTINGS=1
for arg in "$@"; do
	case "$arg" in
		--no-open-settings) OPEN_SETTINGS=0 ;;
		-h|--help)
			echo "Usage: ./install.sh [--no-open-settings]"
			echo
			echo "Builds ClickKit.app, installs it to /Applications (or ~/Applications),"
			echo "launches it, and opens the Accessibility settings pane so the user can"
			echo "grant permission. Use --no-open-settings to skip opening System Settings."
			exit 0
			;;
		*) echo "error: unknown argument: $arg" >&2; exit 64 ;;
	esac
done

if [ "$(uname -s)" != "Darwin" ]; then
	echo "error: ClickKit only supports macOS." >&2
	exit 1
fi

OS_VERSION="$(sw_vers -productVersion)"
OS_MAJOR="${OS_VERSION%%.*}"
if [ "${OS_MAJOR:-0}" -lt 14 ]; then
	echo "error: ClickKit requires macOS 14 or newer (found $OS_VERSION)." >&2
	exit 1
fi

for tool in swiftc codesign xcrun; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "error: $tool not found. Install Xcode Command Line Tools first:" >&2
		echo "  xcode-select --install" >&2
		exit 1
	fi
done

echo "==> Building ClickKit"
./build.sh

if [ -n "${CLICKKIT_APP_DIR:-}" ]; then
	APP_DIR="${CLICKKIT_APP_DIR}"
	mkdir -p "$APP_DIR"
elif [ -w /Applications ]; then
	APP_DIR="/Applications"
else
	APP_DIR="$HOME/Applications"
	mkdir -p "$APP_DIR"
fi
APP_PATH="$APP_DIR/ClickKit.app"

STAGE="$(mktemp -d "$APP_DIR/.ClickKit.install.XXXXXX")"
trap 'if [ ! -e "$STAGE/previous.app" ]; then rm -rf "$STAGE"; fi' EXIT
ditto "$ROOT/build/ClickKit.app" "$STAGE/ClickKit.app"
codesign --verify --deep --strict "$STAGE/ClickKit.app"

echo "==> Stopping any running ClickKit"
pkill -x ClickKit >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
	pgrep -x ClickKit >/dev/null 2>&1 || break
	sleep 0.1
done
if pgrep -x ClickKit >/dev/null 2>&1; then
	pkill -9 -x ClickKit >/dev/null 2>&1 || true
	sleep 0.2
fi

echo "==> Installing to $APP_PATH"
if [ -e "$APP_PATH" ]; then
    mv "$APP_PATH" "$STAGE/previous.app"
fi
if ! mv "$STAGE/ClickKit.app" "$APP_PATH"; then
    if [ -e "$STAGE/previous.app" ]; then
        mv "$STAGE/previous.app" "$APP_PATH" || echo "Previous app preserved in $STAGE" >&2
    fi
    exit 1
fi
rm -rf "$STAGE/previous.app"

echo "==> Launching ClickKit"
open "$APP_PATH"
sleep 1.2

STATUS="$HOME/Library/Application Support/ClickKit/status.json"
PERMISSION_GRANTED=0
if [ -f "$STATUS" ] && grep -q '"accessibilityGranted" : true' "$STATUS"; then
	PERMISSION_GRANTED=1
fi

if [ "$OPEN_SETTINGS" = "1" ] && [ "$PERMISSION_GRANTED" = "0" ]; then
	open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" >/dev/null 2>&1 || true
fi

echo
echo "ClickKit is installed at $APP_PATH and running."
if [ "$PERMISSION_GRANTED" = "1" ]; then
	echo "Accessibility permission is already granted."
else
	cat <<EOF

One manual step is required before clicks are converted:
  1. In System Settings, add and enable ClickKit:
     - macOS 26/27: Privacy & Security > System & App Protection Override
     - macOS 14/15: Privacy & Security > Accessibility
  2. Authenticate if prompted.
EOF
fi
cat <<EOF
  3. Open ClickKit from the menu bar. A conflict prompt appears only if a
     conflicting macOS gesture setting is enabled.

Check setup state any time with:
  $ROOT/verify.sh
EOF
