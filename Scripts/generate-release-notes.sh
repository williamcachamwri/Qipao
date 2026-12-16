#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_FILE="${1:-$ROOT_DIR/RELEASE_NOTES.md}"
TAG_NAME="${2:-v0.1.0}"
PREV_TAG="${3:-}"

cd "$ROOT_DIR"

if [[ -z "$PREV_TAG" ]]; then
  if git rev-parse "$TAG_NAME" >/dev/null 2>&1; then
    PREV_TAG="$(git describe --tags --abbrev=0 "${TAG_NAME}^" 2>/dev/null || true)"
  else
    PREV_TAG="$(git describe --tags --abbrev=0 2>/dev/null || true)"
  fi
fi

if [[ -n "$PREV_TAG" ]]; then
  RANGE="${PREV_TAG}..HEAD"
else
  RANGE="HEAD"
fi

python3 - "$OUT_FILE" "$TAG_NAME" "$RANGE" <<'PY'
import re, subprocess, sys

out_path, tag_name, git_range = sys.argv[1], sys.argv[2], sys.argv[3]
cmd = ["git", "log", git_range, "--no-merges", "--format=%h|%s"]
if git_range == "HEAD":
    # Initial release: take the most meaningful recent feature/fix commits without flooding 390+ bootstrap lines
    lines = subprocess.check_output(["git", "log", "-n", "40", "--no-merges", "--format=%h|%s"], text=True).splitlines()
else:
    lines = subprocess.check_output(cmd, text=True).splitlines()

groups = {
    "feat": ("### 新功能 (Features)", []),
    "fix": ("### 问题修复 (Bug Fixes)", []),
    "perf": ("### 性能优化 (Performance)", []),
    "refactor": ("### 重构与视觉优化 (Refactor & Style)", []),
    "other": ("### 构建、测试与文档 (Build, CI & Docs)", []),
}

pat = re.compile(r"^(feat|fix|perf|refactor|style|docs|test|build|ci|chore)(?:\(([^)]+)\))?:\s*(.+)$")

for raw in lines:
    if "|" not in raw:
        continue
    sha, subject = raw.split("|", 1)
    if subject.strip().startswith(("chore(release):", "chore: release ")) or "[skip ci]" in subject:
        continue
    m = pat.match(subject.strip())
    if m:
        kind, scope, desc = m.group(1), m.group(2), m.group(3)
        desc = re.sub(r"\s*(?:Coda|MeloX)(?:\s*风格)?\s*", "", desc, flags=re.IGNORECASE)
        entry = f"- **{scope}**: {desc} (`{sha}`)" if scope else f"- {desc} (`{sha}`)"
        if kind in ("feat", "fix", "perf"):
            groups[kind][1].append(entry)
        elif kind in ("refactor", "style"):
            groups["refactor"][1].append(entry)
        else:
            groups["other"][1].append(entry)
    else:
        groups["other"][1].append(f"- {subject.strip()} (`{sha}`)")

# Collect GitHub handles from git authors/emails (e.g. 2741582+williamcachamwri@users.noreply.github.com)
emails = subprocess.check_output(["git", "log", "--format=%ae"], text=True).splitlines()
handles = []
seen = set()
for em in emails:
    m = re.search(r"(?:\d+\+)?([A-Za-z0-9-]+)@users\.noreply\.github\.com", em)
    if m:
        h = m.group(1)
        if h.lower() not in seen:
            seen.add(h.lower())
            handles.append(f"@{h}")
if not handles:
    handles = ["@williamcachamwri"]

out = [
    f"# 气泡音 (Qipao) {tag_name} 更新日志",
    "",
]

for key in ("feat", "fix", "perf", "refactor", "other"):
    title, items = groups[key]
    if items:
        out.append(title)
        out.extend(items)
        out.append("")

out.extend([
    "### 自动更新与首次安装说明",
    "- **已安装 v0.1.4+ 用户**：直接在菜单栏点击 **`气泡音 → 检查更新…`**，通过原生 **Sparkle 2** 弹窗一键下载并自动重启更新（100% 保留系统「隐私与安全性」权限）。",
    "- **首次通过 DMG 全新安装**：将 `气泡音.app` 拖入 `/Applications` 后，若首次启动遇到系统隔离提示，可在终端执行一次：",
    "```bash",
    'xattr -cr "/Applications/气泡音.app"',
    "```",
    "",
    "### 贡献者",
    "- @williamcachamwri",
    "",
])

with open(out_path, "w", encoding="utf-8") as f:
    f.write("\n".join(out))
print(f"Wrote {out_path} ({len(lines)} commits)")
PY
