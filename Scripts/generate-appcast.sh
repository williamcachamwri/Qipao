#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_YML="$ROOT_DIR/project.yml"
APPCAST_PATH="$ROOT_DIR/appcast.xml"

VERSION="${1:-$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$PROJECT_YML" | head -n 1)}"
VERSION="${VERSION#v}"

if [[ $# -ge 2 ]]; then
  BUILD_NUM="$2"
else
  IFS='.' read -r MAJ MIN PAT <<< "$VERSION"
  BUILD_NUM="$(printf "90%02d%02d%02d" "${MAJ:-0}" "${MIN:-1}" "${PAT:-0}")"
fi

ARCHIVE_PATH="${3:-}"
if [[ -n "$ARCHIVE_PATH" && -f "$ARCHIVE_PATH" ]]; then
  BYTE_LENGTH="$(stat -f%z "$ARCHIVE_PATH" 2>/dev/null || stat -c%s "$ARCHIVE_PATH")"
  ARCHIVE_NAME="$(basename "$ARCHIVE_PATH")"
else
  BYTE_LENGTH="0"
  ARCHIVE_NAME="Qipao-${VERSION}-macos-arm64.zip"
fi

PUB_DATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")"
REPO_URL="https://github.com/williamcachamwri/Qipao"
DOWNLOAD_URL="${REPO_URL}/releases/download/v${VERSION}/${ARCHIVE_NAME}"
RELEASE_URL="${REPO_URL}/releases/tag/v${VERSION}"

RECENT_ITEMS="$(git -C "$ROOT_DIR" log -n 8 --no-merges --format='          <li>%s</li>' 2>/dev/null | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g; s/\&lt;li\&gt;/<li>/g; s/\&lt;\/li\&gt;/<\/li>/g' || true)"

cat > "$APPCAST_PATH" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>气泡音 (Qipao) 更新订阅</title>
    <link>${REPO_URL}</link>
    <description>气泡音 (Qipao) macOS 无证书 Sparkle 2.0 更新源</description>
    <language>zh-cn</language>
    <item>
      <title>气泡音 v${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <link>${RELEASE_URL}</link>
      <sparkle:version>${BUILD_NUM}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>${RELEASE_URL}</sparkle:releaseNotesLink>
      <description><![CDATA[
        <h3>气泡音 v${VERSION} 更新记录</h3>
        <ul>
${RECENT_ITEMS}
        </ul>
        <p>贡献者：<a href="https://github.com/williamcachamwri">@williamcachamwri</a></p>
      ]]></description>
      <enclosure
        url="${DOWNLOAD_URL}"
        sparkle:version="${BUILD_NUM}"
        sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
    </item>
  </channel>
</rss>
EOF

# Write strictly self-closing enclosure tag for Sparkle 2 XML parsers
cat > "$APPCAST_PATH" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>气泡音 (Qipao) 更新订阅</title>
    <link>${REPO_URL}</link>
    <description>气泡音 (Qipao) macOS 无证书 Sparkle 2.0 更新源</description>
    <language>zh-cn</language>
    <item>
      <title>气泡音 v${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <link>${RELEASE_URL}</link>
      <sparkle:version>${BUILD_NUM}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <sparkle:releaseNotesLink>${RELEASE_URL}</sparkle:releaseNotesLink>
      <description><![CDATA[
        <h3>气泡音 v${VERSION} 更新记录</h3>
        <ul>
${RECENT_ITEMS}
        </ul>
        <p>贡献者：<a href="https://github.com/williamcachamwri">@williamcachamwri</a></p>
      ]]></description>
      <enclosure
        url="${DOWNLOAD_URL}"
        sparkle:version="${BUILD_NUM}"
        sparkle:shortVersionString="${VERSION}"
        length="${BYTE_LENGTH}"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
EOF

echo "Generated keyless Sparkle appcast at $APPCAST_PATH (v${VERSION}, build ${BUILD_NUM}, length ${BYTE_LENGTH})"
