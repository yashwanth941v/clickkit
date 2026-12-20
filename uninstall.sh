#!/bin/bash
# Stops ClickKit and removes the app, preferences, status file, and login item.
set -u

pkill -x ClickKit >/dev/null 2>&1 || true
sleep 0.5

for APP in "/Applications/ClickKit.app" "$HOME/Applications/ClickKit.app"; do
	if [ -d "$APP" ]; then
		rm -rf "$APP"
		echo "removed $APP"
	fi
done

defaults delete com.yashwanth.clickkit >/dev/null 2>&1 || true
rm -rf "$HOME/Library/Application Support/ClickKit"
tccutil reset Accessibility com.yashwanth.clickkit >/dev/null 2>&1 || true
osascript -e 'tell application "System Events" to delete login item "ClickKit"' >/dev/null 2>&1 || true

echo "ClickKit uninstalled. If it still appears in System Settings > Login Items or Privacy & Security, remove it there."
