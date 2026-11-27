#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:-DerivedData/Build/Products/Debug/QishuiMac.app}"
test -f "$APP_PATH/Contents/MacOS/QishuiMac"
test -f "$APP_PATH/Contents/Frameworks/libMetaSecML.dylib"
echo "Verified QishuiMac bundle and embedded libMetaSecML.dylib at $APP_PATH"
