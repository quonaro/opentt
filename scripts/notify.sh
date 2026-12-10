#!/usr/bin/env bash
# Уведомление в Telegram. Молча выходит, если секреты не заданы.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

STATUS="${1:-info}"

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "telegram secrets are not set, skipping notification"
  exit 0
fi

VER="-"
TAG="-"
APPLIED="-"
SIZE="-"
URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/releases/tag/${RELEASE_TAG:-}"

if [ -f work/target.env ]; then
  # shellcheck disable=SC1091
  source work/target.env || true
  VER="${TIKTOK_VERSION:-$VER}"
  TAG="${RELEASE_TAG:-$TAG}"
fi
if [ -f out/build-info.json ]; then
  APPLIED="$(python3 -c "import json;print(json.load(open('out/build-info.json'))['applied_patches'])" 2>/dev/null || echo "-")"
  SIZE="$(python3 -c "import json;d=json.load(open('out/build-info.json'));print(round(d['apk_size']/1048576,1))" 2>/dev/null || echo "-") MB"
fi

case "$STATUS" in
  success) ICON="✅"; TITLE="TikTok HushFeed собран" ;;
  failure) ICON="❌"; TITLE="Сборка TikTok HushFeed упала" ;;
  skip)    ICON="😴"; TITLE="Новых патчей нет" ;;
  *)       ICON="ℹ️"; TITLE="TikTok HushFeed" ;;
esac

TEXT="$ICON *$TITLE*
TikTok: \`$VER\`
Патчи: \`$TAG\`
Патчей применено: $APPLIED
Размер: $SIZE
Релиз: $URL"

curl -fsS -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
  -d "chat_id=${TELEGRAM_CHAT_ID}" \
  -d "parse_mode=Markdown" \
  --data-urlencode "text=$TEXT" \
  -d "disable_web_page_preview=true" >/dev/null
echo "telegram notification sent"
