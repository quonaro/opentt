#!/usr/bin/env bash
# Проверки: официальный APK (подпись TikTok + версия) и результат патчинга.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MODE="${1:-stock}"
source work/target.env

PKG="$(python3 -c "import json;print(json.load(open('config.json'))['package'])")"
GOOD_CERT="$(python3 -c "import json;print(json.load(open('config.json'))['tiktok_cert_sha256'])")"
MIN_PATCHES="$(python3 -c "import json;print(json.load(open('config.json'))['min_applied_patches'])")"

if [ -n "${ANDROID_BUILD_TOOLS:-}" ] && [ -x "$ANDROID_BUILD_TOOLS/apksigner" ]; then
  BT="$ANDROID_BUILD_TOOLS"
else
  BT="$(ls -d "${ANDROID_HOME:-/opt/dev/android-sdk}"/build-tools/* 2>/dev/null | sort -V | tail -1)"
fi
AAPT2="$BT/aapt2"
APKSIGNER="$BT/apksigner"
[ -x "$AAPT2" ] && [ -x "$APKSIGNER" ] || { echo "ERROR: android build-tools not found"; exit 1; }

badging() { "$AAPT2" dump badging "$1" 2>/dev/null | head -1; }

check_version() {
  local apk="$1" line vcode vname
  line="$(badging "$apk" || true)"
  case "$line" in
    "package: name='$PKG'"*) ;;
    *) echo "ERROR: unexpected package: $line"; return 1 ;;
  esac
  vcode="$(printf '%s' "$line" | sed -n "s/.*versionCode='\\([0-9]*\\)'.*/\\1/p")"
  vname="$(printf '%s' "$line" | sed -n "s/.*versionName='\\([^']*\\)'.*/\\1/p")"
  echo "  versionName=$vname versionCode=$vcode"
  [ "$vname" = "$TIKTOK_VERSION" ] || { echo "ERROR: versionName $vname != $TIKTOK_VERSION"; return 1; }
  [ "$vcode" = "$VERSION_CODE" ] || { echo "ERROR: versionCode $vcode != $VERSION_CODE"; return 1; }
}

if [ "$MODE" = "stock" ]; then
  echo "::group::verifying stock bundle"
  rm -rf work/unpack && mkdir -p work/unpack
  unzip -q -o "$BUNDLE" -d work/unpack

  BASE=""
  # базовый APK: сплиты конфигов тоже отдают тот же package, поэтому ищем по launcher-activity
  for apk in work/unpack/*.apk; do
    [ -f "$apk" ] || continue
    if badging "$apk" | grep -q 'launchable-activity'; then BASE="$apk"; break; fi
  done
  if [ -z "$BASE" ]; then
    for apk in work/unpack/*.apk; do
      case "$(basename "$apk")" in base.apk|com.*.apk) BASE="$apk"; break;; esac
    done
  fi
  if [ -z "$BASE" ]; then
    echo "bundle has no inner apk, treating as single apk"
    BASE="$BUNDLE"
  fi
  echo "base apk: $BASE"
  check_version "$BASE"

  CERT="$("$APKSIGNER" verify --print-certs "$BASE" 2>/dev/null | grep -m1 'SHA-256 digest' | awk '{print $NF}')"
  echo "  cert sha256: $CERT"
  if [ "$CERT" != "$GOOD_CERT" ]; then
    echo "ERROR: certificate mismatch, refusing to patch a repacked apk"
    exit 1
  fi
  echo "stock apk is the official TikTok build"
  echo "BASE_APK=$BASE" >> work/target.env
  echo "::endgroup::"

elif [ "$MODE" = "patched" ]; then
  APK="${2:?usage: verify.sh patched <apk>}"
  SIGNER="$(python3 -c "import json;print(json.load(open('config.json')).get('signer_cert_sha256',''))")"
  echo "::group::verifying patched apk"
  check_version "$APK"

  set +e
  OUT="$("$APKSIGNER" verify --min-sdk-version 24 -v --print-certs "$APK" 2>&1)"
  RC=$?
  set -e
  printf '%s\n' "$OUT" | head -6
  if [ "$RC" -ne 0 ] || ! printf '%s\n' "$OUT" | head -1 | grep -q '^Verifies'; then
    echo "ERROR: patched apk signature invalid (apksigner rc=$RC)"
    exit 1
  fi
  if [ -n "$SIGNER" ]; then
    CERT="$(printf '%s\n' "$OUT" | python3 -c '
import re, sys
t = sys.stdin.read()
m = re.search(r"certificate SHA-256 digest:\s*([0-9a-fA-F]{64})", t)
print(m.group(1).lower() if m else "")
')"
    if [ -z "$CERT" ]; then
      echo "---- apksigner output ----"
      printf '%s\n' "$OUT" | tail -15
      echo "--------------------------"
      echo "ERROR: cannot read signer certificate from apksigner output"
      exit 1
    fi
    echo "  signer sha256: $CERT"
    [ "$CERT" = "$SIGNER" ] || { echo "ERROR: apk signed with an unexpected key"; exit 1; }
  fi
  APPLIED="$(grep -c '^INFO: Applied:' work/patch.log || true)"
  echo "  applied patches: $APPLIED"
  [ "$APPLIED" -ge "$MIN_PATCHES" ] || { echo "ERROR: only $APPLIED patches applied (<$MIN_PATCHES)"; exit 1; }
  echo "patched apk ok"
  echo "::endgroup::"
else
  echo "unknown mode: $MODE"; exit 1
fi
