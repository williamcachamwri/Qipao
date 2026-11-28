#!/usr/bin/env bash
set -euo pipefail

# Builds a minimalist Light Mode Retina macOS DMG installer with custom volume icon,
# hidden dot-directories, and exact 600x360 Finder icon-view geometry (zero scrollbars).
#
# Usage: ./Scripts/build-dmg.sh <path-to-气泡音.app> <output-dmg-path>

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_SRC="${1:?Usage: ./Scripts/build-dmg.sh <气泡音.app> <output.dmg>}"
DMG_OUT="${2:?Usage: ./Scripts/build-dmg.sh <气泡音.app> <output.dmg>}"
VOL_NAME="气泡音"
TEMPLATE_DS_STORE="$ROOT_DIR/Scripts/dmg-layout.DS_Store"

WORK_DIR="$(mktemp -d /tmp/qipao-dmg-work.XXXXXX)"
BG_DIR="$WORK_DIR/bg"
STAGE_DIR="$WORK_DIR/stage"
RW_DMG="$WORK_DIR/rw.dmg"

cleanup() {
  if [[ -d "/Volumes/$VOL_NAME" ]]; then
    hdiutil detach "/Volumes/$VOL_NAME" -force -quiet 2>/dev/null || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

mkdir -p "$BG_DIR" "$STAGE_DIR/.background"

# 1. Render @1x + @2x Retina background.tiff
swift "$ROOT_DIR/Scripts/render-dmg-background.swift" "$BG_DIR"
cp "$BG_DIR/background.tiff" "$STAGE_DIR/.background/background.tiff"

# 2. Stage 气泡音.app & Applications symlink
cp -R "$APP_SRC" "$STAGE_DIR/气泡音.app"
ln -s /Applications "$STAGE_DIR/Applications"

# 3. Install custom VolumeIcon.icns if available
if [[ -f "$APP_SRC/Contents/Resources/AppIcon.icns" ]]; then
  cp "$APP_SRC/Contents/Resources/AppIcon.icns" "$STAGE_DIR/.VolumeIcon.icns"
elif [[ -f "$ROOT_DIR/Docs/qipao.png" ]]; then
  ICONSET="$WORK_DIR/VolIcon.iconset"
  mkdir -p "$ICONSET"
  sips -z 512 512 "$ROOT_DIR/Docs/qipao.png" --out "$ICONSET/icon_256x256@2x.png" >/dev/null 2>&1 || true
  sips -z 1024 1024 "$ROOT_DIR/Docs/qipao.png" --out "$ICONSET/icon_512x512@2x.png" >/dev/null 2>&1 || true
  iconutil -c icns "$ICONSET" -o "$STAGE_DIR/.VolumeIcon.icns" 2>/dev/null || true
fi

# 4. If a pre-calibrated Finder .DS_Store exists (e.g. in headless GitHub Actions CI), seed it first
if [[ -f "$TEMPLATE_DS_STORE" ]]; then
  cp "$TEMPLATE_DS_STORE" "$STAGE_DIR/.DS_Store"
fi

# 5. Create writable UDRW image so we can set Finder geometry & volume icon flags
if [[ -d "/Volumes/$VOL_NAME" ]]; then
  hdiutil detach "/Volumes/$VOL_NAME" -force -quiet 2>/dev/null || true
fi

hdiutil create -srcfolder "$STAGE_DIR" -volname "$VOL_NAME" -fs HFS+ -format UDRW -ov "$RW_DMG" >/dev/null

MOUNT_DIR="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" | awk -F '\t' '/\/Volumes\// {print $3; exit}')"

if [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]] && command -v SetFile >/dev/null 2>&1; then
  SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
  SetFile -a V "$MOUNT_DIR/.VolumeIcon.icns" 2>/dev/null || true
fi
chflags hidden "$MOUNT_DIR/.background" 2>/dev/null || true

# 6. Configure exact Finder window geometry (600x388 frame = 600x360 canvas) & icon coordinates
if [[ "${CI:-false}" != "true" ]] && pgrep -x Finder >/dev/null 2>&1; then
  osascript <<EOF >/dev/null 2>&1 || true
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {240, 180, 840, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "气泡音.app" of container window to {170, 170}
    set position of item "Applications" of container window to {430, 170}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
  sync
  if [[ -f "$MOUNT_DIR/.DS_Store" ]]; then
    cp "$MOUNT_DIR/.DS_Store" "$TEMPLATE_DS_STORE"
  fi
fi

rm -rf "$MOUNT_DIR/.fseventsd" "$MOUNT_DIR/.Trashes" 2>/dev/null || true
sync
hdiutil detach "$MOUNT_DIR" -quiet

# 7. Convert to compressed read-only UDZO DMG
mkdir -p "$(dirname "$DMG_OUT")"
rm -f "$DMG_OUT"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$DMG_OUT" >/dev/null
echo "Built luxury Retina DMG -> $DMG_OUT"
