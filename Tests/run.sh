#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
temporary="$(mktemp -d)"
trap 'rm -rf "$temporary"' EXIT
xcrun swiftc -parse-as-library -swift-version 5 -F/System/Library/PrivateFrameworks \
    -framework MultitouchSupport Sources/{Config,Log,UpdateController,DockQuit,Multitouch,TouchMonitor}.swift \
    Tests/Regression.swift -o "$temporary/check"
"$temporary/check" "$@"
