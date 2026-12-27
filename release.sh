#!/bin/bash
# One-command release: bump version, build signed universal DMG, commit, tag,
# push, and publish a GitHub release with the DMG and its SHA-256 checksum.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

usage() {
	cat <<'EOF'
Usage: ./release.sh patch|minor|major
       ./release.sh X.Y.Z

Optional: set RELEASE_NOTES in the environment to override the generated
release notes (commit subjects since the previous tag).

Current release signing uses Developer ID Application when available, else the
self-signed ClickKit Code Signing certificate in the login keychain.
EOF
}

BUMP="${1:-}"
if [ -z "$BUMP" ] || [ "$BUMP" = "-h" ] || [ "$BUMP" = "--help" ]; then
	usage
	exit 0
fi

for tool in git gh security shasum; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "error: $tool is required." >&2
		exit 1
	fi
done

if ! gh auth status >/dev/null 2>&1; then
	echo "error: gh is not authenticated. Run: gh auth login" >&2
	exit 1
fi

if [ -n "$(git status --porcelain)" ]; then
	echo "error: working tree is not clean. Commit your changes before releasing." >&2
	git status --short >&2
	exit 1
fi

INFO="$ROOT/Resources/Info.plist"
AGENTS="$ROOT/AGENTS.md"
CURRENT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO")"
CURRENT_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO")"

if ! [[ "$CURRENT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
	echo "error: current version is not X.Y.Z: $CURRENT_VERSION" >&2
	exit 1
fi
if ! [[ "$CURRENT_BUILD" =~ ^[0-9]+$ ]]; then
	echo "error: current build is not a number: $CURRENT_BUILD" >&2
	exit 1
fi

case "$BUMP" in
	patch)
		IFS=. read -r V_MAJOR V_MINOR V_PATCH <<< "$CURRENT_VERSION"
		NEW_VERSION="$V_MAJOR.$V_MINOR.$((V_PATCH + 1))"
		;;
	minor)
		IFS=. read -r V_MAJOR V_MINOR V_PATCH <<< "$CURRENT_VERSION"
		NEW_VERSION="$V_MAJOR.$((V_MINOR + 1)).0"
		;;
	major)
		IFS=. read -r V_MAJOR V_MINOR V_PATCH <<< "$CURRENT_VERSION"
		NEW_VERSION="$((V_MAJOR + 1)).0.0"
		;;
	*)
		if ! [[ "$BUMP" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
			echo "error: expected patch, minor, major, or X.Y.Z (got: $BUMP)" >&2
			exit 1
		fi
		NEW_VERSION="$BUMP"
		;;
esac

NEW_BUILD="$((CURRENT_BUILD + 1))"
TAG="v$NEW_VERSION"

python3 - "$CURRENT_VERSION" "$NEW_VERSION" <<'PYTHON'
import sys
current, new = sys.argv[1:]
parts = list(map(int, new.split(".")))
if new != ".".join(map(str, parts)) or max(parts) > sys.maxsize or parts <= list(map(int, current.split("."))):
    raise SystemExit(f"error: expected a canonical X.Y.Z newer than {current}, got {new}")
PYTHON
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null 2>&1; then
	echo "error: tag $TAG already exists." >&2
	exit 1
fi
if gh release view "$TAG" >/dev/null 2>&1; then
	echo "error: GitHub release $TAG already exists." >&2
	exit 1
fi

# Refuse to publish an ad-hoc build: it would make users re-grant Accessibility
# on every future update.
if [ -n "${CODESIGN_IDENTITY:-}" ]; then
    echo "error: unset CODESIGN_IDENTITY so release signing uses a stable identity." >&2
    exit 1
fi
if security find-identity -v -p codesigning 2>/dev/null | grep -q 'Developer ID Application'; then
	SIGN_KIND="developer-id"
elif security find-certificate -c "ClickKit Code Signing" >/dev/null 2>&1; then
	SIGN_KIND="self-signed"
else
	echo "error: no Developer ID Application or ClickKit Code Signing identity found." >&2
	echo "Create/import a stable code signing certificate before releasing." >&2
	exit 1
fi

echo "==> Releasing ClickKit $NEW_VERSION (build $NEW_BUILD) [$SIGN_KIND]"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $NEW_VERSION" "$INFO"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEW_BUILD" "$INFO"

python3 - "$AGENTS" "$NEW_VERSION" "$NEW_BUILD" <<'PY'
import re
import sys
path, version, build = sys.argv[1:4]
text = open(path, encoding="utf-8").read()
text, version_count = re.subn(r'("version": ")[^"]*(")', rf'\g<1>{version}\g<2>', text)
text, build_count = re.subn(r'("build": ")[^"]*(")', rf'\g<1>{build}\g<2>', text)
if version_count != 1 or build_count != 1:
    raise SystemExit(f"AGENTS.md status example not updated cleanly (version matches={version_count}, build matches={build_count})")
open(path, "w", encoding="utf-8").write(text)
PY

PREV_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"

echo "==> Building universal DMG"
./make-dmg.sh
./Tests/run.sh --signed

DMG="$ROOT/dist/ClickKit.dmg"
CHECKSUM_FILE="$ROOT/dist/ClickKit.dmg.sha256"
if [ ! -f "$DMG" ]; then
	echo "error: $DMG was not produced." >&2
	exit 1
fi
shasum -a 256 "$DMG" | awk '{print $1}' > "$CHECKSUM_FILE"
echo "==> SHA-256: $(cat "$CHECKSUM_FILE")"

if [ -z "${RELEASE_NOTES:-}" ]; then
	if [ -n "$PREV_TAG" ]; then
		RELEASE_NOTES="$(git log --pretty=format:'- %s' "$PREV_TAG..HEAD")"
	else
		RELEASE_NOTES="$(git log --pretty=format:'- %s' -12 HEAD)"
	fi
fi

if [ "$SIGN_KIND" = "developer-id" ]; then
	SIGN_NOTE="- Signed with Developer ID Application."
else
	SIGN_NOTE="- Signed with the ClickKit Code Signing certificate (self-signed); not notarized yet. First install: move ClickKit to Applications, open it, click Done, then allow it in System Settings > Privacy & Security > Open Anyway."
fi
FULL_NOTES="${RELEASE_NOTES}

- Universal arm64 + x86_64
- SHA-256 checksum published as ClickKit.dmg.sha256
${SIGN_NOTE}"

echo "==> Committing and tagging"
git diff --check
git add "$INFO" "$AGENTS"
git commit -q -m "Release ClickKit $NEW_VERSION"
git tag "$TAG"

BRANCH="$(git symbolic-ref --short HEAD)"
echo "==> Pushing $BRANCH and $TAG"
git push -q origin "$BRANCH"
git push -q origin "$TAG"

echo "==> Publishing GitHub release"
gh release create "$TAG" "$DMG" "$CHECKSUM_FILE" \
	--title "ClickKit $NEW_VERSION" \
	--notes "$FULL_NOTES" >/dev/null

echo "Released ClickKit $NEW_VERSION: https://github.com/yashwanth941v/clickkit/releases/tag/$TAG"
