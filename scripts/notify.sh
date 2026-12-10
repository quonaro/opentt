#!/usr/bin/env bash
# Уведомление в Telegram-канал: версия, число патчей, прямая ссылка на APK и sha256.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

STATUS="${1:-info}"

if [ -z "${TELEGRAM_BOT_TOKEN:-}" ] || [ -z "${TELEGRAM_CHAT_ID:-}" ]; then
  echo "telegram secrets are not set, skipping notification"
  exit 0
fi

API="${TELEGRAM_API_BASE:-https://api.telegram.org}"

VER="-"; TAG="-"; APPLIED="-"; SIZE_MB="-"; SHA="-"; TAGNAME="-"
[ -f work/target.env ] && { source work/target.env; VER="${TIKTOK_VERSION:-$VER}"; TAG="${PATCHES_TAG:-$TAG}"; TAGNAME="${RELEASE_TAG:-}"; }
if [ -f out/build-info.json ]; then
  read -r APPLIED SIZE_MB SHA <<<"$(python3 -c '
import json
d=json.load(open("out/build-info.json"))
print(d["applied_patches"], round(d["apk_size"]/1048576,1), d["apk_sha256"])
' 2>/dev/null || echo "- - -")"
fi

REL_URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/releases/tag/${TAGNAME}"
APK_NAME="TikTok-${VER}-HushFeed.apk"
APK_URL="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/releases/download/${TAGNAME}/${APK_NAME}"

case "$STATUS" in
  success) ICON="✅"; TITLE="Новый TikTok HushFeed" ;;
  failure) ICON="❌"; TITLE="Сборка TikTok HushFeed упала" ;;
  *)       ICON="ℹ️"; TITLE="TikTok HushFeed" ;;
esac

if [ "$STATUS" = "failure" ]; then
  TEXT="$ICON *$TITLE*
Версия: \`$VER\`
Патчи: \`$TAG\`
Логи: $REL_URL/../../actions"
else
  TEXT="$ICON *$TITLE*

📱 TikTok: \`$VER\`
🧩 Патчи: \`$TAG\` ($APPLIED применено)
📦 Размер: $SIZE_MB МБ
🔑 SHA-256: \`$SHA\`

[Скачать APK]($APK_URL)"
fi

curl -fsS --max-time 60 -X POST "$API/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
  -d "chat_id=${TELEGRAM_CHAT_ID}" \
  -d "parse_mode=Markdown" \
  -d "disable_web_page_preview=false" \
  --data-urlencode "text=$TEXT" >/dev/null

echo "telegram notification sent to $TELEGRAM_CHAT_ID"
