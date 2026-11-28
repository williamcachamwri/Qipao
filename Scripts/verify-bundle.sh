#!/usr/bin/env bash
set -euo pipefail

APP_PATH="${1:-DerivedData/Build/Products/Debug/气泡音.app}"
test -f "$APP_PATH/Contents/MacOS/Qipao"
test -f "$APP_PATH/Contents/Frameworks/libMetaSecML.dylib"
echo "Verified 气泡音.app (Qipao target) and embedded libMetaSecML.dylib at $APP_PATH"
