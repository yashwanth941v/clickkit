#!/bin/bash
# Builds a universal ClickKit.app and packages it as dist/ClickKit.dmg.
# Uses a Developer ID Application identity and notarizes when available.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

DIST="$ROOT/dist"
DMG="$DIST/ClickKit.dmg"
APP="$ROOT/build/ClickKit.app"
STAGE="$DIST/dmg-stage"

DEVELOPER_ID="${CODESIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ {print $2; exit}')}"
SELF_SIGNED_ID=""
if [ -n "$DEVELOPER_ID" ]; then
	export CODESIGN_IDENTITY="$DEVELOPER_ID"
elif security find-certificate -c "ClickKit Code Signing" >/dev/null 2>&1; then
	SELF_SIGNED_ID="ClickKit Code Signing"
	export CODESIGN_IDENTITY="$SELF_SIGNED_ID"
else
	echo "No Developer ID Application or ClickKit Code Signing identity found; building ad-hoc (not notarized)." >&2
	echo "Ad-hoc releases make users re-grant Accessibility after every update." >&2
	export CODESIGN_IDENTITY="-"
fi

CLICKKIT_UNIVERSAL=1 ./build.sh

if [ -n "$DEVELOPER_ID" ]; then
	echo "==> Signing app with Developer ID and hardened runtime"
	codesign --force --options runtime --timestamp \
		--sign "$DEVELOPER_ID" --identifier com.yashwanth.clickkit "$APP"
fi

echo "==> Creating DMG"
rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST"
ditto "$APP" "$STAGE/ClickKit.app"
cp "$ROOT/LICENSE" "$ROOT/CREDITS.md" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "ClickKit" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
hdiutil verify "$DMG" >/dev/null

if [ -n "$DEVELOPER_ID" ]; then
	codesign --force --sign "$DEVELOPER_ID" --timestamp "$DMG"
	if [ -n "${NOTARY_PROFILE:-}" ]; then
		echo "==> Submitting DMG for notarization"
		xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
		xcrun stapler staple "$DMG"
		echo "Notarized and stapled."
	else
		echo "warning: NOTARY_PROFILE is not set; DMG is signed but not notarized." >&2
	fi
else
	echo "warning: no Developer ID Application identity; DMG is self-signed and not notarized." >&2
	if [ -n "$SELF_SIGNED_ID" ]; then
		codesign --force --sign "$SELF_SIGNED_ID" --timestamp=none "$DMG" >/dev/null 2>&1 || true
	else
		echo "warning: no ClickKit Code Signing identity either; DMG app is ad-hoc (Accessibility must be re-granted after updates)." >&2
	fi
fi

echo "Built: $DMG"
