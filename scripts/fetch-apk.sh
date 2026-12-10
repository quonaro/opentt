#!/usr/bin/env bash
# Скачивает официальный бандл TikTok нужной версии с APKPure.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source work/target.env

PKG="$(python3 -c "import json;print(json.load(open('config.json'))['package'])")"
UA='Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36'

if [ -z "${VERSION_CODE:-}" ]; then
  echo "ERROR: VERSION_CODE is empty, resolve.sh must set it"; exit 1
fi

echo "::group::request download url"
curl -fsSL --retry 3 --max-time 120 -A "$UA" \
  -H "x-cv: 3208237" -H "x-sv: 33" -H "x-abis: arm64-v8a,armeabi-v7a" \
  "https://api.pureapk.com/m/v3/cms/app_version?hl=en&package_name=${PKG}" \
  -o work/app_version.pb

URL="$(python3 - "$PKG" "$VERSION_CODE" <<'PY'
import base64, re, sys
pkg, code = sys.argv[1], sys.argv[2]
data = open("work/app_version.pb", "rb").read()
found = {}
for m in re.finditer(rb"https://download\.pureapk\.com/b/(APK|XAPK)/([A-Za-z0-9_\-]+)", data):
    kind, seg = m.group(1).decode(), m.group(2).decode()
    try:
        decoded = base64.urlsafe_b64decode(seg + "=" * (-len(seg) % 4)).decode("utf-8", "replace")
    except Exception:
        continue
    if not decoded.startswith(pkg + "_"):
        continue
    parts = decoded.split("_")
    if len(parts) < 2 or parts[1] != code:
        continue
    chunk = data[m.start():m.start() + 900]
    out = bytearray()
    for ch in chunk:
        if 32 <= ch < 127:
            out.append(ch)
        else:
            break
    found.setdefault(kind, out.decode())
if not found:
    sys.exit("no download url for versionCode " + code)
print(found.get("XAPK") or found["APK"])
PY
)"
[ -n "$URL" ] || { echo "ERROR: download url not resolved" >&2; exit 1; }
echo "url resolved"
echo "::endgroup::"

echo "::group::download bundle"
BUNDLE="work/tiktok-${TIKTOK_VERSION}.bundle"
curl -fSL --retry 4 --retry-delay 3 --max-time 1800 -A "$UA" -o "$BUNDLE" "$URL"
SZ=$(stat -c %s "$BUNDLE")
echo "downloaded: $SZ bytes"
[ "$SZ" -gt 50000000 ] || { echo "ERROR: bundle too small, download likely failed" >&2; exit 1; }
file "$BUNDLE"
echo "::endgroup::"

printf 'BUNDLE=%s\n' "$BUNDLE" >> work/target.env
