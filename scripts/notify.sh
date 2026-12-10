#!/usr/bin/env bash
# Уведомление в Telegram-канал. Прикрепляет APK, если это возможно.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

STATUS="${1:-info}"
APK="${APK_PATH:-}"

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "telegram secrets are not set, skipping notification"
  exit 0
fi

API="${TELEGRAM_API_BASE:-https://api.telegram.org}"

VER="-"; TAG="-"; APPLIED="-"; SIZE_MB="-"
[ -f work/target.env ] && { source work/target.env; VER="${TIKTOK_VERSION:-$VER}"; TAG="${RELEASE_TAG:-$TAG}"; }
if [ -f out/build-info.json ]; then
  APPLIED="$(python3 -c "import json;print(json.load(open('out/build-info.json'))['applied_patches'])" 2>/dev/null || echo "-")"
  SIZE_MB="$(python3 -c "import json;print(round(json.load(open('out/build-info.json'))['apk_size']/1048576,1))" 2>/dev/null || echo "-")"
fi

REL_URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/releases/tag/${RELEASE_TAG:-}"

case "$STATUS" in
  success) ICON="✅"; TITLE="TikTok HushFeed собран" ;;
  failure) ICON="❌"; TITLE="Сборка TikTok HushFeed упала" ;;
  *)       ICON="ℹ️"; TITLE="TikTok HushFeed" ;;
esac

CAPTION="$ICON *$TITLE*
TikTok: \`$VER\`
Патчи: \`$TAG\`
Патчей: $APPLIED · Размер: ${SIZE_MB} МБ
Релиз: $REL_URL"

send_text() {
  curl -fsS --max-time 60 -X POST "$API/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
    -d "chat_id=${TELEGRAM_CHAT_ID}" \
    -d "parse_mode=Markdown" \
    -d "disable_web_page_preview=true" \
    --data-urlencode "text=$1" >/dev/null
}

send_doc() {
  local file="$1"
  curl -fsS --max-time 1800 -X POST "$API/bot${TELEGRAM_BOT_TOKEN}/sendDocument" \
    -F "chat_id=${TELEGRAM_CHAT_ID}" \
    -F "parse_mode=Markdown" \
    -F "caption=$CAPTION" \
    -F "document=@${file}" >/dev/null
}

if [ "$STATUS" = "success" ] && [ -n "$APK" ] && [ -f "$APK" ]; then
  BYTES=$(stat -c %s "$APK")
  LIMIT=$((50 * 1024 * 1024))
  if [ "$BYTES" -le "$LIMIT" ]; then
    echo "sending apk ($((BYTES / 1048576)) MB) via $API"
    send_doc "$APK"
  elif [ -n "${TELEGRAM_LOCAL_API:-}" ]; then
    echo "sending apk ($((BYTES / 1048576)) MB) via local Bot API server"
    send_doc "$APK"
  else
    echo "apk is $((BYTES / 1048576)) MB (> 50 MB Bot API limit), sending link instead"
    send_text "$CAPTION
_Файл больше 50 МБ — Bot API не даёт прикрепить. Скачивание по ссылке выше._"
  fi
else
  send_text "$CAPTION"
fi

echo "telegram notification sent to $TELEGRAM_CHAT_ID"
