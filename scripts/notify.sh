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
REPO="${REPO_SLUG:-${GITHUB_REPOSITORY:-quonaro/opentt}}"
SERVER="${GITHUB_SERVER_URL:-https://github.com}"

VER="?"; TAG="?"; TAGNAME=""; APPLIED="?"
if [ -f work/target.env ]; then
  # shellcheck disable=SC1091
  source work/target.env
  VER="${TIKTOK_VERSION:-?}"
  TAG="${PATCHES_TAG:-?}"
  TAGNAME="${RELEASE_TAG:-}"
  APPLIED="${PATCH_COUNT:-?}"
fi

APK="out/TikTok-${VER}-HushFeed.apk"
SIZE_MB="?"; SHA="?"
if [ -f "$APK" ]; then
  BYTES="$(stat -c %s "$APK")"
  SIZE_MB="$(awk -v b="$BYTES" 'BEGIN{printf "%.1f", b/1048576}')"
  SHA="$(sha256sum "$APK" | awk '{print $1}')"
elif [ -f out/SHA256SUMS.txt ]; then
  SHA="$(awk '{print $1}' out/SHA256SUMS.txt | head -1)"
fi

APK_URL="${SERVER}/${REPO}/releases/download/${TAGNAME}/TikTok-${VER}-HushFeed.apk"
REL_URL="${SERVER}/${REPO}/releases/tag/${TAGNAME}"

case "$STATUS" in
  success) ICON="✅"; TITLE="Новый TikTok HushFeed" ;;
  failure) ICON="❌"; TITLE="Сборка TikTok HushFeed упала" ;;
  *)       ICON="ℹ️"; TITLE="TikTok HushFeed" ;;
esac

if [ "$STATUS" = "failure" ]; then
  TEXT="$ICON *$TITLE*
Версия: \`$VER\`
Патчи: \`$TAG\`
Логи: ${SERVER}/${REPO}/actions"
else
  TEXT="$ICON *$TITLE*

📱 TikTok: \`$VER\`
🧩 Патчи: \`$TAG\` ($APPLIED применено)
📦 Размер: ${SIZE_MB} МБ
🔑 SHA-256: \`$SHA\`

[Скачать APK]($APK_URL)"
fi

curl -fsS --max-time 60 -X POST "$API/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
  -d "chat_id=${TELEGRAM_CHAT_ID}" \
  -d "parse_mode=Markdown" \
  --data-urlencode "text=$TEXT" >/dev/null

echo "telegram notification sent to $TELEGRAM_CHAT_ID"
