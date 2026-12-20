#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="TwoFingerRightClick"
BUNDLE_ID="com.yashwanth.TwoFingerRightClick"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
MIN_MACOS="13.0"

# Signing with a stable identity keeps the Accessibility permission across
# rebuilds. Fall back to ad-hoc signing if no development identity is present.
SIGN_IDENTITY="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun swiftc \
	-O -whole-module-optimization \
	-swift-version 5 \
	-target "arm64-apple-macos${MIN_MACOS}" \
	-F/System/Library/PrivateFrameworks \
	-framework MultitouchSupport \
	-framework AppKit \
	-framework CoreGraphics \
	-framework IOKit \
	-framework ServiceManagement \
	-o "$APP/Contents/MacOS/$APP_NAME" \
	"$ROOT"/Sources/*.swift

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ -n "$SIGN_IDENTITY" ]; then
	echo "Signing with: $SIGN_IDENTITY"
	codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP"
else
	echo "warning: no Apple Development identity found; signing ad-hoc." >&2
	echo "warning: Accessibility permission will need to be re-granted after rebuilds." >&2
	codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
fi

codesign --verify --verbose=2 "$APP"
echo "Built: $APP"
