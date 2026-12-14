#!/usr/bin/env bash
# Non-blocking AI bilingual release notes generator for Fullsail
# (modeled on yetone/magpie-releases/scripts/notes.sh).
#
# Usage:
#   scripts/notes.sh <tag> <end-ref> <out-dir>
#   scripts/notes.sh --self-test
#
# Always exits 0 on API failure so a release is NEVER blocked by LLM outage or
# quota exhaustion. Releases missing `<!-- lang:zh -->` are healed automatically
# every hour by `.github/workflows/notes-heal.yml`.
set -u

if [ "${1:-}" = "--self-test" ]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  git -C "$TMP" init -q
  git -C "$TMP" config user.name test
  git -C "$TMP" config user.email test@example.com
  touch "$TMP/a.txt"
  git -C "$TMP" add a.txt
  git -C "$TMP" commit -q -m "feat(fullsail): initial smoke"
  git -C "$TMP" tag v0.1.0
  echo hi > "$TMP/a.txt"
  git -C "$TMP" add a.txt
  git -C "$TMP" commit -q -m $'fix(update): patch rollback race\n\nUrgent: critical boot rollback fix'
  git -C "$TMP" tag v0.1.1
  OUT="$TMP/out"
  (cd "$TMP" && DEEPSEEK_API_KEY="" bash "$0" v0.1.1 v0.1.1 "$OUT")
  grep -qF "Urgent release:" "$OUT/changelog.md"
  grep -qx "true" "$OUT/urgent"
  echo "[fullsail:notes] self-test passed"
  exit 0
fi

CURRENT_TAG="$1"
END="$2"
OUT="$3"
URL="${DEEPSEEK_URL:-https://api.deepseek.com/chat/completions}"
MODEL="${DEEPSEEK_MODEL:-deepseek-chat}"
DEEPSEEK_API_KEY="${DEEPSEEK_API_KEY:-}"

mkdir -p "$OUT"
: > "$OUT/llm"

PREV_TAG="$(git tag --sort=-v:refname | grep -A1 "^${CURRENT_TAG}$" | tail -n 1 || true)"
if [ -z "$PREV_TAG" ] || [ "$PREV_TAG" = "$CURRENT_TAG" ]; then
  PREV_TAG="$(git rev-list --max-parents=0 "$END" | tail -n 1)"
fi

if [ "$PREV_TAG" = "$(git rev-parse "$END" 2>/dev/null || echo "$END")" ]; then
  COMMITS="$(git log -n 1 "$END" --pretty=format:'%s' --no-merges)"
  RANGE="$END"
else
  COMMITS="$(git log "${PREV_TAG}..${END}" --pretty=format:'%s' --no-merges)"
  RANGE="${PREV_TAG}..${END}"
fi

if [ -z "$COMMITS" ]; then
  echo none >> "$OUT/llm"
fi

# Detect `Urgent: <reason>` Git trailers for stable channel penetration
URGENT="$(git log "$RANGE" --no-merges --format='%(trailers:key=Urgent,valueonly,separator=%x0A)' \
  | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' \
  | { grep -v '^$' || true; } \
  | awk '!seen[$0]++' \
  | paste -sd ';' - | sed 's/;/; /g')"

if [ -n "$URGENT" ]; then
  echo true > "$OUT/urgent"
else
  echo false > "$OUT/urgent"
fi

call_deepseek() {
  local prompt="$1"
  local payload resp content
  payload="$(jq -n --arg model "$MODEL" --arg prompt "$prompt" \
    '{model: $model, messages: [{role: "user", content: $prompt}]}')"
  resp="$(curl -sS --max-time 180 "$URL" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $DEEPSEEK_API_KEY" \
    -d "$payload" 2>/dev/null || true)"
  content="$(printf '%s' "$resp" | jq -r '.choices[0].message.content // empty' 2>/dev/null || true)"
  if [ -z "$content" ]; then
    echo "::warning::DeepSeek returned empty notes: $(printf '%s' "$resp" | head -c 300)" >&2
  fi
  printf '%s' "$content"
}

CHANGELOG_EN=""
CHANGELOG_ZH=""

if [ -n "$DEEPSEEK_API_KEY" ] && [ -n "$COMMITS" ]; then
  PROMPT_EN="Generate concise, user-friendly release notes in English Markdown from these git commits. Group by Features, Bug Fixes, and Improvements. Skip trivial internal noise. Output ONLY the markdown body.

Commits:
$COMMITS"
  CHANGELOG_EN="$(call_deepseek "$PROMPT_EN")"
  if [ -n "$CHANGELOG_EN" ]; then
    echo en >> "$OUT/llm"
  fi

  PROMPT_ZH="请根据以下 git 提交记录，面向桌面软件用户生成简洁清晰、去技术黑话的中文 Markdown 更新日志（按新功能、问题修复、体验优化分组）。只输出正文内容，不要多余寒暄。

提交记录：
$COMMITS"
  CHANGELOG_ZH="$(call_deepseek "$PROMPT_ZH")"
  if [ -n "$CHANGELOG_ZH" ]; then
    echo zh >> "$OUT/llm"
  fi
fi

if [ -z "$CHANGELOG_EN" ]; then
  CHANGELOG_EN="$(printf '### Changes\n\n'; printf '%s\n' "${COMMITS:-Various improvements and bug fixes}" | sed 's/^/- /')"
fi

{
  if [ -n "$URGENT" ]; then
    echo "**Urgent release:** $URGENT"
    echo
  fi
  printf '%s\n' "$CHANGELOG_EN"
  echo
  echo "### Verification"
  echo
  echo "Verified with offline Ed25519 signature (\`SHA256SUMS.sig\`) and GitHub SLSA Build Provenance."
  if [ -n "$CHANGELOG_ZH" ]; then
    echo
    echo "<!-- lang:zh -->"
    if [ -n "$URGENT" ]; then
      echo "**紧急发布：** $URGENT"
      echo
    fi
    printf '%s\n' "$CHANGELOG_ZH"
  fi
} > "$OUT/changelog.md"
