#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${1:?Usage: ./Scripts/sign-app.sh /path/to/气泡音.app}"

if [[ ! -d "$APP_DIR" ]]; then
  echo "Error: App bundle not found at $APP_DIR" >&2
  exit 1
fi

if [[ -f "$HOME/.config/qipao/signing.env" ]]; then
  # shellcheck disable=SC1090
  source "$HOME/.config/qipao/signing.env"
fi

IDENTITY="${QIPAO_SIGNING_IDENTITY:--}"
CERT_SHA1="${QIPAO_SIGNING_CERT_SHA1:-}"
KEYCHAIN_PATH="${QIPAO_SIGNING_KEYCHAIN:-}"
BUNDLE_ID="${QIPAO_BUNDLE_ID:-local.qipao.desktop}"

CODESIGN_KC_ARGS=()
FIND_KC_ARGS=()
if [[ -n "$KEYCHAIN_PATH" && -f "$KEYCHAIN_PATH" ]]; then
  if [[ -n "${QIPAO_SIGNING_KEYCHAIN_PASSWORD:-}" ]]; then
    security unlock-keychain -p "$QIPAO_SIGNING_KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" 2>/dev/null || true
  fi
  CODESIGN_KC_ARGS=(--keychain "$KEYCHAIN_PATH")
  FIND_KC_ARGS=("$KEYCHAIN_PATH")
fi

SIGN_TARGET="$IDENTITY"
if [[ "$IDENTITY" != "-" ]]; then
  if [[ -n "$CERT_SHA1" ]] && security find-identity -p codesigning "${FIND_KC_ARGS[@]}" 2>/dev/null | grep -qi "$CERT_SHA1"; then
    SIGN_TARGET="$CERT_SHA1"
  elif security find-identity -p codesigning "${FIND_KC_ARGS[@]}" 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    SIGN_TARGET="$IDENTITY"
  else
    echo "Warning: Signing identity '$IDENTITY' not found; falling back to ad-hoc signing." >&2
    SIGN_TARGET="-"
    CERT_SHA1=""
  fi
fi

sign_nested() {
  local target="$1"
  if [[ -e "$target" ]]; then
    codesign --force --sign "$SIGN_TARGET" "${CODESIGN_KC_ARGS[@]}" --timestamp=none "$target"
  fi
}

SPARKLE_DIR="$APP_DIR/Contents/Frameworks/Sparkle.framework"
if [[ -d "$SPARKLE_DIR" ]]; then
  # Sign Sparkle 2 nested bundles inside-out per Apple TN2206 & Sparkle signing rules (never --deep)
  sign_nested "$SPARKLE_DIR/Versions/B/XPCServices/Downloader.xpc"
  sign_nested "$SPARKLE_DIR/Versions/B/XPCServices/Installer.xpc"
  sign_nested "$SPARKLE_DIR/Versions/B/Autoupdate"
  sign_nested "$SPARKLE_DIR/Versions/B/Updater.app"
  sign_nested "$SPARKLE_DIR"
fi

sign_nested "$APP_DIR/Contents/Frameworks/libMetaSecML.dylib"

if [[ "$SIGN_TARGET" != "-" && -n "$CERT_SHA1" ]]; then
  REQ="designated => identifier \"${BUNDLE_ID}\" and certificate leaf = H\"${CERT_SHA1}\""
else
  REQ="designated => identifier \"${BUNDLE_ID}\""
fi

codesign --force --sign "$SIGN_TARGET" "${CODESIGN_KC_ARGS[@]}" --timestamp=none -r="$REQ" "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "Signed $APP_DIR (identity: $SIGN_TARGET)"
