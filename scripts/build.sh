#!/usr/bin/env bash
# Склейка сплитов + патчинг + подпись.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source work/target.env
mkdir -p tools out work/tmp

echo "::group::tools"
MORPHE_URL="$(python3 -c "import json;print(json.load(open('config.json'))['tools']['morphe']['url'])")"
MORPHE_SHA="$(python3 -c "import json;print(json.load(open('config.json'))['tools']['morphe']['sha256'])")"
APKED_URL="$(python3 -c "import json;print(json.load(open('config.json'))['tools']['apkeditor']['url'])")"
APKED_SHA="$(python3 -c "import json;print(json.load(open('config.json'))['tools']['apkeditor']['sha256'])")"

if [ ! -f tools/morphe.jar ]; then curl -fSL --retry 3 -o tools/morphe.jar "$MORPHE_URL"; fi
echo "$MORPHE_SHA  tools/morphe.jar" | sha256sum -c -
if [ ! -f tools/apkeditor.jar ]; then curl -fSL --retry 3 -o tools/apkeditor.jar "$APKED_URL"; fi
echo "$APKED_SHA  tools/apkeditor.jar" | sha256sum -c -
echo "::endgroup::"

echo "::group::keystore"
[ -n "${KEYSTORE_B64:-}" ] || { echo "ERROR: KEYSTORE_B64 secret is not set"; exit 1; }
[ -n "${KEYSTORE_PASSWORD:-}" ] || { echo "ERROR: KEYSTORE_PASSWORD secret is not set"; exit 1; }
printf '%s' "$KEYSTORE_B64" | base64 -d > work/key.p12
chmod 600 work/key.p12
keytool -list -keystore work/key.p12 -storepass "$KEYSTORE_PASSWORD" >/dev/null
echo "keystore ok"
echo "::endgroup::"

echo "::group::merge splits"
BASE="${BASE_APK:?BASE_APK not set, run verify.sh stock first}"
if [ "$(basename "$BASE")" != "base.apk" ]; then
  cp -f "$BASE" work/unpack/base.apk
fi
java -jar tools/apkeditor.jar m -i work/unpack -o work/standalone.apk \
  -clean-meta -extractNativeLibs true
ls -l work/standalone.apk
echo "::endgroup::"

echo "::group::patch"
set +e
java -Xmx8g -jar tools/morphe.jar patch work/standalone.apk \
  -p "$PATCHES_FILE" \
  -o "out/TikTok-${TIKTOK_VERSION}-HushFeed.apk" \
  --keystore work/key.p12 \
  --keystore-password "$KEYSTORE_PASSWORD" \
  --keystore-entry-alias "${KEYSTORE_ALIAS:-opentt}" \
  --keystore-entry-password "$KEYSTORE_PASSWORD" \
  -t work/tmp 2>&1 | tee work/patch.log
RC=${PIPESTATUS[0]}
set -e
[ "$RC" -eq 0 ] || { echo "ERROR: patcher exited with $RC"; exit 1; }
echo "::endgroup::"

APK="out/TikTok-${TIKTOK_VERSION}-HushFeed.apk"
[ -f "$APK" ] || { echo "ERROR: patched apk missing"; exit 1; }

bash scripts/verify.sh patched "$APK"

echo "::group::build info"
APK_SHA="$(sha256sum "$APK" | awk '{print $1}')"
cat > out/build-info.json <<JSON
{
  "app": "TikTok",
  "package": "$(python3 -c "import json;print(json.load(open('config.json'))['package'])")",
  "tiktok_version": "$TIKTOK_VERSION",
  "version_code": $VERSION_CODE,
  "patches_repo": "$(python3 -c "import json;print(json.load(open('config.json'))['patches_repo'])")",
  "patches_tag": "$PATCHES_TAG",
  "patches_sha256": "$(sha256sum "$PATCHES_FILE" | awk '{print $1}')",
  "morphe_version": "$(python3 -c "import json;print(json.load(open('config.json'))['tools']['morphe']['version'])")",
  "apkeditor_version": "$(python3 -c "import json;print(json.load(open('config.json'))['tools']['apkeditor']['version'])")",
  "applied_patches": $(grep -c '^INFO: Applied:' work/patch.log || echo 0),
  "apk_sha256": "$APK_SHA",
  "apk_size": $(stat -c %s "$APK"),
  "built_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "built_by": "github-actions run ${GITHUB_RUN_ID:-local}"
}
JSON
cat out/build-info.json
sha256sum "$APK" > out/SHA256SUMS.txt
echo "::endgroup::"
