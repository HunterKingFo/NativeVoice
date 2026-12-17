#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then echo '需要 macOS 26 和 Xcode 26 或更新版本'; exit 1; fi
xcrun --sdk macosx --show-sdk-version
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
APP="$PWD/dist/NativeVoice.app"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/NativeVoice" "$APP/Contents/MacOS/NativeVoice"
cp Info.plist "$APP/Contents/Info.plist"
# Local development signature; no Apple notarization.
codesign --force --sign - "$APP"
echo "Built: $APP"
open "$APP"
