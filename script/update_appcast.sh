#!/usr/bin/env bash
set -euo pipefail

# Adds a built release archive to feed/appcast.xml with Sparkle's EdDSA signature, so an installed
# OpenQuota can find, verify, and install it.
#
# Usage: script/update_appcast.sh <path-to-zip> <release-tag>
#   script/update_appcast.sh dist/OpenQuota-0.7.20.zip v0.7.20
#
# The private key is read from the maintainer's login Keychain (create it once with Sparkle's
# `generate_keys`; its public half is SPARKLE_PUBLIC_KEY in script/build_and_run.sh). On a machine
# without that Keychain item, export the key and pass it by file:
#   SPARKLE_PRIVATE_KEY_FILE=key.txt script/update_appcast.sh dist/OpenQuota-0.7.20.zip v0.7.20
#
# Items already in feed/appcast.xml are preserved, so older installs keep their own tag's download
# URLs. The archive itself is not committed; only its signed entry is.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FEED_DIR="$ROOT_DIR/feed"
REPO="hxutixnnn/OpenQuota"

ZIP="${1:-}"
TAG="${2:-}"
if [ ! -f "$ZIP" ]; then
  echo "usage: $0 <path-to-zip> <release-tag>   (no such zip: ${ZIP:-<missing>})" >&2
  exit 2
fi
case "$TAG" in
  v[0-9]*) ;;
  *) echo "usage: $0 <path-to-zip> <release-tag>   (tag must look like v0.7.20)" >&2; exit 2 ;;
esac

GA="$(find "$ROOT_DIR/.build/artifacts" -type f -name generate_appcast 2>/dev/null | head -n 1)"
if [ ! -x "$GA" ]; then
  echo "generate_appcast not found under .build/artifacts; run 'swift build' first." >&2
  exit 1
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$FEED_DIR"
if [ -f "$FEED_DIR/appcast.xml" ]; then
  cp "$FEED_DIR/appcast.xml" "$STAGE/appcast.xml"
fi
cp "$ZIP" "$STAGE/$(basename "$ZIP")"

before=0
[ -f "$STAGE/appcast.xml" ] && before=$(grep -c '<item>' "$STAGE/appcast.xml" || true)

if [ -n "${SPARKLE_PRIVATE_KEY_FILE:-}" ]; then
  # shellcheck disable=SC2086
  cat "$SPARKLE_PRIVATE_KEY_FILE" | "$GA" --ed-key-file - \
    --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
    --maximum-versions 0 \
    "$STAGE"
else
  "$GA" --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" \
    --maximum-versions 0 \
    "$STAGE"
fi

if [ ! -f "$STAGE/appcast.xml" ]; then
  echo "generate_appcast produced no appcast.xml" >&2
  exit 1
fi

after=$(grep -c '<item>' "$STAGE/appcast.xml" || true)
if [ "$after" -le "$before" ]; then
  echo "appcast gained no item (before=$before after=$after); nothing written" >&2
  exit 1
fi

cp "$STAGE/appcast.xml" "$FEED_DIR/appcast.xml"
echo "==> feed/appcast.xml now lists $after item(s), newest $TAG"
