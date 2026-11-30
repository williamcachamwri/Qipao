#!/usr/bin/env bash
set -euo pipefail

# 按指定处理器架构构建、裁剪、签名并打包独立发行产物（支持苹果芯片与英特尔双独立包）
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCH="${1:?Usage: ./Scripts/build-release-arch.sh <arm64|x86_64> [version]}"

if [[ "$ARCH" != "arm64" && "$ARCH" != "x86_64" ]]; then
  echo "Error: Unsupported architecture '$ARCH' (expected arm64 or x86_64)" >&2
  exit 1
fi

cd "$ROOT_DIR"

VERSION="${2:-$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$ROOT_DIR/project.yml" | head -n 1)}"
VERSION="${VERSION#v}"

if [[ "$ARCH" == "x86_64" ]]; then
  FEED_URL="https://github.com/williamcachamwri/Qipao/releases/latest/download/appcast-x86_64.xml"
else
  FEED_URL="https://github.com/williamcachamwri/Qipao/releases/latest/download/appcast.xml"
fi

DERIVED_DIR="$ROOT_DIR/build/DerivedData-${ARCH}"

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --quiet
fi

xcodebuild \
  -project Qipao.xcodeproj \
  -scheme Qipao \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DIR" \
  ARCHS="$ARCH" \
  ONLY_ACTIVE_ARCH=NO \
  QIPAO_SU_FEED_URL="$FEED_URL" \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_DIR="$DERIVED_DIR/Build/Products/Release/气泡音.app"

# 裁剪内嵌动态库与自动更新框架为单一目标架构以最小化安装包体积
thin_macho() {
  local bin="$1"
  if [[ -f "$bin" ]] && lipo -archs "$bin" >/dev/null 2>&1; then
    local archs
    archs="$(lipo -archs "$bin")"
    if [[ "$archs" != "$ARCH" ]] && echo "$archs" | grep -qw "$ARCH"; then
      lipo "$bin" -thin "$ARCH" -output "${bin}.thin"
      mv -f "${bin}.thin" "$bin"
      chmod 755 "$bin"
    fi
  fi
}

thin_macho "$APP_DIR/Contents/Frameworks/libMetaSecML.dylib"
SPARKLE_VER_DIR="$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B"
if [[ -d "$SPARKLE_VER_DIR" ]]; then
  thin_macho "$SPARKLE_VER_DIR/Sparkle"
  thin_macho "$SPARKLE_VER_DIR/Autoupdate"
  thin_macho "$SPARKLE_VER_DIR/Updater.app/Contents/MacOS/Updater"
  thin_macho "$SPARKLE_VER_DIR/XPCServices/Downloader.xpc/Contents/MacOS/Downloader"
  thin_macho "$SPARKLE_VER_DIR/XPCServices/Installer.xpc/Contents/MacOS/Installer"
fi

/usr/libexec/PlistBuddy -c "Set :SUFeedURL ${FEED_URL}" "$APP_DIR/Contents/Info.plist"

"$ROOT_DIR/Scripts/sign-app.sh" "$APP_DIR"

mkdir -p "$ROOT_DIR/dist"
ZIP_PATH="$ROOT_DIR/dist/Qipao-${VERSION}-macos-${ARCH}.zip"
DMG_PATH="$ROOT_DIR/dist/Qipao-${VERSION}-macos-${ARCH}.dmg"

rm -f "$ZIP_PATH" "$DMG_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"
CI=true "$ROOT_DIR/Scripts/build-dmg.sh" "$APP_DIR" "$DMG_PATH"

echo "Built ${ARCH} release artifacts:"
echo "  ZIP -> $ZIP_PATH ($(du -h "$ZIP_PATH" | cut -f1))"
echo "  DMG -> $DMG_PATH ($(du -h "$DMG_PATH" | cut -f1))"
