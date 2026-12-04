#!/usr/bin/env bash
# Regenerates the iOS asset catalog of provider icons from the Mac app's SVGs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/Sources/OpenUsage/Resources/ProviderIcons"
DEST="$ROOT/Apps/iOS/Shared/ProviderIcons.xcassets"

rm -rf "$DEST"
mkdir -p "$DEST"
echo '{ "info": { "author": "xcode", "version": 1 } }' > "$DEST/Contents.json"
for svg in "$SRC"/*.svg; do
  id="$(basename "$svg" .svg)"
  set_dir="$DEST/provider-$id.imageset"
  mkdir -p "$set_dir"
  cp "$svg" "$set_dir/$id.svg"
  cat > "$set_dir/Contents.json" <<JSON
{
  "images": [ { "filename": "$id.svg", "idiom": "universal" } ],
  "info": { "author": "xcode", "version": 1 },
  "properties": { "preserves-vector-representation": true, "template-rendering-intent": "template" }
}
JSON
done
