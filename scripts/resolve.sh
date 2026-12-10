#!/usr/bin/env bash
# Определяет последний стабильный релиз патчей, скачивает .mpp и спрашивает у Morphe,
# какую версию TikTok этот бандл поддерживает (list-versions — источник истины).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
mkdir -p work tools

cfg() { python3 -c "import json,sys;v=json.load(open('config.json'));print(eval('v'+sys.argv[1]))" "$1"; }

PATCH_REPO="$(cfg "['patches_repo']")"
PKG="$(cfg "['package']")"

# ---------- инструменты ----------
MORPHE_URL="$(cfg "['tools']['morphe']['url']")"
MORPHE_SHA="$(cfg "['tools']['morphe']['sha256']")"
if [ ! -f tools/morphe.jar ]; then
  curl -fSL --retry 3 -o tools/morphe.jar "$MORPHE_URL"
fi
echo "$MORPHE_SHA  tools/morphe.jar" | sha256sum -c -

# ---------- релиз патчей ----------
echo "::group::resolve patches release"
REL_JSON="$(gh api "repos/$PATCH_REPO/releases?per_page=30")"
read -r TAG MPP_ASSET SUMS_ASSET <<<"$(printf '%s' "$REL_JSON" | python3 -c '
import json,sys
rels=[r for r in json.load(sys.stdin) if not r["draft"] and not r["prerelease"]]
if not rels: sys.exit("no stable release")
r=rels[0]; tag=r["tag_name"]
want="patches-%s.mpp" % tag.lstrip("v")
names=[a["name"] for a in r["assets"]]
mpp=want if want in names else next((n for n in names if n.endswith(".mpp") and "dev" not in n), "")
sums="SHA256SUMS.txt" if "SHA256SUMS.txt" in names else ""
print(tag, mpp, sums)
')"
[ -n "$TAG" ] && [ -n "$MPP_ASSET" ] || { echo "cannot resolve patch asset"; exit 1; }
echo "patches release: $TAG ($MPP_ASSET)"
echo "::endgroup::"

# Ранний выход: если релиз с этим тегом патчей уже собран — бандл даже не качаем.
PATCH_SUFFIX="-hf${TAG#v}"
if [ "${FORCE:-false}" != "true" ] && gh release list -R "$GITHUB_REPOSITORY" --limit 100 --json tagName -q '.[].tagName' 2>/dev/null | grep -q -- "$PATCH_SUFFIX$"; then
  echo "already have a build for patches $TAG -> nothing to build (no download)"
  printf 'PATCHES_TAG=%s\nSKIP=true\n' "$TAG" | tee work/target.env
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    { echo "patches_tag=$TAG"; echo "skip=true"; } >> "$GITHUB_OUTPUT"
  fi
  exit 0
fi

gh release download "$TAG" -R "$PATCH_REPO" -p "$MPP_ASSET" -D work --clobber
if [ -n "$SUMS_ASSET" ]; then
  gh release download "$TAG" -R "$PATCH_REPO" -p "$SUMS_ASSET" -D work --clobber
  echo "::group::verify checksum"
  ( cd work && grep " $MPP_ASSET\$" SHA256SUMS.txt | sha256sum -c - )
  echo "::endgroup::"
else
  echo "WARN: release has no SHA256SUMS.txt, skipping checksum" >&2
fi

# ---------- целевая версия (спрашиваем сам бандл) ----------
echo "::group::resolve supported tiktok version"
java -jar tools/morphe.jar list-versions --patches="work/$MPP_ASSET" -f "$PKG" > work/list-versions.log 2>&1 || {
  cat work/list-versions.log; echo "ERROR: list-versions failed"; exit 1;
}
read -r TIKTOK_VERSION VERSION_CODE PATCH_COUNT <<<"$(python3 - <<'PY'
import re
text = open("work/list-versions.log").read()
m = re.search(r"(\d+\.\d+\.\d+)\s*\[versionCodes:\s*([^\]]+)\]\s*\((\d+)\s+patches\)", text)
if not m:
    raise SystemExit("no compatible version in list-versions output")
ver, codes, count = m.group(1), m.group(2), m.group(3)
c = re.search(r"(?:ARM64_V8A|ARMEABI_V7A|X86_64|X86)=(\d+)", codes)
print(ver, c.group(1) if c else "", count)
PY
)"
[ -n "$TIKTOK_VERSION" ] || { echo "ERROR: cannot determine target version"; exit 1; }
echo "target: TikTok $TIKTOK_VERSION (versionCode $VERSION_CODE, $PATCH_COUNT patches)"
echo "::endgroup::"

RELEASE_TAG="tiktok-${TIKTOK_VERSION}-hf${TAG#v}"
SKIP=false
if gh release view "$RELEASE_TAG" >/dev/null 2>&1; then
  SKIP=true
  echo "release $RELEASE_TAG already exists -> nothing to build"
fi

{
  echo "TIKTOK_VERSION=$TIKTOK_VERSION"
  echo "VERSION_CODE=$VERSION_CODE"
  echo "PATCHES_TAG=$TAG"
  echo "PATCHES_FILE=work/$MPP_ASSET"
  echo "PATCH_COUNT=$PATCH_COUNT"
  echo "RELEASE_TAG=$RELEASE_TAG"
  echo "SKIP=$SKIP"
} | tee work/target.env

printf '%s' "$REL_JSON" | python3 -c '
import json,sys
rels=[r for r in json.load(sys.stdin) if not r["draft"] and not r["prerelease"]]
open("work/patches-notes.md","w").write(rels[0].get("body") or "")
' || true

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "tiktok_version=$TIKTOK_VERSION"
    echo "patches_tag=$TAG"
    echo "release_tag=$RELEASE_TAG"
    echo "skip=$SKIP"
  } >> "$GITHUB_OUTPUT"
fi
