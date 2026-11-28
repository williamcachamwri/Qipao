#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_YML="$ROOT_DIR/project.yml"

usage() {
  cat <<'EOF'
用法:
  ./Scripts/bump-version.sh <patch|minor|major|X.Y.Z>

示例:
  ./Scripts/bump-version.sh patch     # 0.1.0 -> 0.1.1 (build 9000101)
  ./Scripts/bump-version.sh minor     # 0.1.0 -> 0.2.0 (build 9000200)
  ./Scripts/bump-version.sh major     # 0.1.0 -> 1.0.0 (build 9010000)
  ./Scripts/bump-version.sh 0.2.1     # 指定版本号
EOF
  exit 1
}

[[ $# -ge 1 ]] || usage

CURRENT_VER="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$PROJECT_YML" | head -n 1)"
if [[ -z "$CURRENT_VER" ]]; then
  echo "Error: Could not read MARKETING_VERSION from project.yml" >&2
  exit 1
fi

IFS='.' read -r MAJOR MINOR PATCH <<< "$CURRENT_VER"
MAJOR="${MAJOR:-0}"
MINOR="${MINOR:-1}"
PATCH="${PATCH:-0}"

TARGET="$1"
case "$TARGET" in
  patch)
    PATCH=$((PATCH + 1))
    NEW_VER="${MAJOR}.${MINOR}.${PATCH}"
    ;;
  minor)
    MINOR=$((MINOR + 1))
    PATCH=0
    NEW_VER="${MAJOR}.${MINOR}.${PATCH}"
    ;;
  major)
    MAJOR=$((MAJOR + 1))
    MINOR=0
    PATCH=0
    NEW_VER="${MAJOR}.${MINOR}.${PATCH}"
    ;;
  *)
    NEW_VER="${TARGET#v}"
    if [[ ! "$NEW_VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      echo "Error: Version '$TARGET' must match X.Y.Z or be patch|minor|major" >&2
      exit 1
    fi
    IFS='.' read -r MAJOR MINOR PATCH <<< "$NEW_VER"
    ;;
esac

NEW_BUILD="$(printf "90%d%02d%02d" "$MAJOR" "$MINOR" "$PATCH")"

perl -pi -e "s/MARKETING_VERSION:\s*\"[0-9.]+\"/MARKETING_VERSION: \"${NEW_VER}\"/g" "$PROJECT_YML"
perl -pi -e "s/CURRENT_PROJECT_VERSION:\s*\"[0-9]+\"/CURRENT_PROJECT_VERSION: \"${NEW_BUILD}\"/g" "$PROJECT_YML"

if command -v xcodegen >/dev/null 2>&1; then
  (cd "$ROOT_DIR" && xcodegen generate --quiet)
fi

chmod +x "$ROOT_DIR/Scripts/generate-release-notes.sh" 2>/dev/null || true

if [[ -x "$ROOT_DIR/Scripts/generate-release-notes.sh" ]]; then
  "$ROOT_DIR/Scripts/generate-release-notes.sh" "$ROOT_DIR/RELEASE_NOTES.md" "v${NEW_VER}"
fi

# IMPORTANT: Never regenerate appcast.xml during version bump!
# Only CI (after building, code-signing, zipping, and EdDSA-signing the release archive)
# may update appcast.xml so clients never see an unsigned or 404 update entry.

echo "Bumped 气泡音 (Qipao): ${CURRENT_VER} -> ${NEW_VER} (build ${NEW_BUILD})"
