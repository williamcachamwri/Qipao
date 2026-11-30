#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_YML="$ROOT_DIR/project.yml"
APPCAST_PATH="${5:-$ROOT_DIR/appcast.xml}"

if [[ -f "$HOME/.config/qipao/signing.env" && -z "${SPARKLE_EDDSA_PRIVATE_KEY:-}" ]]; then
  # shellcheck disable=SC1090
  source "$HOME/.config/qipao/signing.env"
fi

VERSION="${1:-$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$PROJECT_YML" | head -n 1)}"
VERSION="${VERSION#v}"

if [[ $# -ge 2 && -n "${2:-}" ]]; then
  BUILD_NUM="$2"
else
  IFS='.' read -r MAJ MIN PAT <<< "$VERSION"
  BUILD_NUM="$(printf "90%d%02d%02d" "${MAJ:-0}" "${MIN:-1}" "${PAT:-0}")"
fi

ARCHIVE_PATH="${3:-}"
ED_SIGNATURE="${4:-}"
ALLOW_UNSIGNED="${QIPAO_ALLOW_UNSIGNED_APPCAST:-0}"

if [[ -n "$ARCHIVE_PATH" && -f "$ARCHIVE_PATH" ]]; then
  BYTE_LENGTH="$(stat -f%z "$ARCHIVE_PATH" 2>/dev/null || stat -c%s "$ARCHIVE_PATH")"
  ARCHIVE_NAME="$(basename "$ARCHIVE_PATH")"
  if [[ -z "$ED_SIGNATURE" && -n "${SPARKLE_EDDSA_PRIVATE_KEY:-}" ]]; then
    ED_SIGNATURE="$(swift "$ROOT_DIR/Scripts/sign-eddsa.swift" "$ARCHIVE_PATH")"
  fi
else
  BYTE_LENGTH="0"
  ARCHIVE_NAME="Qipao-${VERSION}-macos-arm64.zip"
fi

if [[ -z "$ED_SIGNATURE" && "$ALLOW_UNSIGNED" != "1" ]]; then
  echo "Error: Refusing to generate Sparkle appcast without EdDSA signature (set SPARKLE_EDDSA_PRIVATE_KEY or pass archive + key)." >&2
  exit 1
fi

PUB_DATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")"
REPO_URL="https://github.com/williamcachamwri/Qipao"
DOWNLOAD_URL="${QIPAO_APPCAST_DOWNLOAD_URL:-${REPO_URL}/releases/download/v${VERSION}/${ARCHIVE_NAME}}"
RELEASE_URL="${REPO_URL}/releases/tag/v${VERSION}"

# Generate clean, structured Chinese HTML release notes for Sparkle's native SUUpdateAlert WebView
NOTES_HTML="$(python3 - "$ROOT_DIR" "v${VERSION}" <<'PY'
import html, re, subprocess, sys

root_dir, tag_name = sys.argv[1], sys.argv[2]

def git_out(args):
    try:
        return subprocess.check_output(["git", "-C", root_dir] + args, text=True, stderr=subprocess.DEVNULL).strip()
    except Exception:
        return ""

prev_tag = ""
if git_out(["rev-parse", tag_name]):
    prev_tag = git_out(["describe", "--tags", "--abbrev=0", f"{tag_name}^"])
else:
    prev_tag = git_out(["describe", "--tags", "--abbrev=0"])

if prev_tag:
    raw_lines = git_out(["log", f"{prev_tag}..HEAD", "--no-merges", "--format=%h|%s"]).splitlines()
else:
    raw_lines = git_out(["log", "-n", "12", "--no-merges", "--format=%h|%s"]).splitlines()

# Filter out automated appcast sync commits
filtered = []
for line in raw_lines:
    if "[skip ci]" in line or "同步 v" in line:
        continue
    filtered.append(line)

if not filtered:
    filtered = git_out(["log", "-n", "6", "--no-merges", "--format=%h|%s"]).splitlines()

scope_labels = {
    "mac": "桌面架构",
    "player": "播放内核",
    "audio": "音频引擎",
    "sparkle": "自动更新",
    "updater": "自动更新",
    "ui": "界面交互",
    "login": "扫码登录",
    "dmg": "安装包设计",
    "lyrics": "桌面与逐字歌词",
    "menubar": "菜单栏控制",
    "release": "构建与发布",
    "appcast": "更新源",
}

pat = re.compile(r"^(feat|fix|perf|refactor|style|docs|test|build|ci|chore)(?:\(([^)]+)\))?:\s*(.+)$")
bullets = []

for raw in filtered:
    if "|" not in raw:
        continue
    sha, subj = raw.split("|", 1)
    subj = subj.strip()
    m = pat.match(subj)
    if m:
        kind, scope, desc = m.group(1), m.group(2), m.group(3).strip()
        if kind in ("chore", "ci") and ("bump" in desc.lower() or "同步" in desc):
            continue
        if scope and scope.lower() == "release" and desc.startswith("发布 v"):
            continue
        esc_desc = html.escape(desc)
        if scope:
            label = scope_labels.get(scope.lower(), scope)
            bullets.append(f"<li><strong>{html.escape(label)}：</strong>{esc_desc}</li>")
        else:
            prefix = {"feat": "新增特性", "fix": "问题修复", "perf": "性能优化", "refactor": "架构优化"}.get(kind, "")
            if prefix:
                bullets.append(f"<li><strong>{prefix}：</strong>{esc_desc}</li>")
            else:
                bullets.append(f"<li>{esc_desc}</li>")
    else:
        bullets.append(f"<li>{html.escape(subj)}</li>")

if not bullets:
    bullets.append(f"<li><strong>版本维护：</strong>气泡音 {html.escape(tag_name)} 稳定性与体验优化。</li>")

ver_clean = html.escape(tag_name.lstrip("v"))
out = [
    f"<h2>版本 {ver_clean}</h2>",
    "<ul>",
] + [f"  {b}" for b in bullets] + [
    "</ul>",
]
print("\n".join(out))
PY
)"

SIG_ATTR=""
if [[ -n "$ED_SIGNATURE" ]]; then
  SIG_ATTR="
        sparkle:edSignature=\"${ED_SIGNATURE}\""
fi

# Note: Intentionally omit <sparkle:releaseNotesLink> so Sparkle renders <description> directly inside its native popup WebView!
cat > "$APPCAST_PATH" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>气泡音 (Qipao) 软件更新</title>
    <link>${REPO_URL}</link>
    <description>气泡音 (Qipao) 原生 Sparkle 2 自动更新源</description>
    <language>zh-cn</language>
    <item>
      <title>气泡音 ${VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <link>${RELEASE_URL}</link>
      <sparkle:version>${BUILD_NUM}</sparkle:version>
      <sparkle:shortVersionString>${VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[
${NOTES_HTML}
      ]]></description>
      <enclosure
        url="${DOWNLOAD_URL}"
        sparkle:version="${BUILD_NUM}"
        sparkle:shortVersionString="${VERSION}"${SIG_ATTR}
        length="${BYTE_LENGTH}"
        type="application/octet-stream" />
    </item>
  </channel>
</rss>
EOF

if command -v xmllint >/dev/null 2>&1; then
  xmllint --noout "$APPCAST_PATH"
fi

echo "Generated Sparkle 2 appcast at $APPCAST_PATH (v${VERSION}, build ${BUILD_NUM}, length ${BYTE_LENGTH}, signed: $([[ -n "$ED_SIGNATURE" ]] && echo yes || echo no))"
