#!/usr/bin/env bash
# Builds the OpenQuota iPhone app + widget with the free Personal Team and installs it.
#   script/ios_install.sh                     build, sign, install on the paired iPhone
#   script/ios_install.sh --build-only        build and sign only
#   script/ios_install.sh --simulator [name]  build, install and launch in the iOS Simulator
# Free-team installs expire after 7 days; re-run this script to renew.
set -euo pipefail

TEAM="${OPENQUOTA_IOS_TEAM:-42ULQ3VDTK}"
DEVICE="${OPENQUOTA_IOS_DEVICE:-00008120-001E18561140201E}"
BUNDLE_ID="com.hxutixnnn.openquota.ios"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS_DIR="$ROOT/Apps/iOS"
DERIVED="$ROOT/.build/ios"

mode="device"
sim_name="iPhone 18 Pro"
case "${1:-}" in
  --simulator) mode="simulator"; sim_name="${2:-$sim_name}" ;;
  --build-only) mode="build" ;;
  "") ;;
  *) echo "Unknown option: $1" >&2; exit 2 ;;
esac

# A stale incremental build can pair an old App Group id in code with a new one in the
# entitlements. iOS then writes that suite into the app's private container, the widget
# never sees the pairing, and the app looks healthy. Fail the build instead.
verify_app_group() {
  local app="$1" ent bin expected bad
  expected="$(sed -n 's/^ *static let groupID = "\([^"]*\)".*$/\1/p' "$IOS_DIR/Shared/SharedStore.swift")"
  [[ -n "$expected" ]] || { echo "Cannot read SharedStore.groupID" >&2; exit 1; }
  for ent in "$IOS_DIR/App/OpenQuotaiOS.entitlements" "$IOS_DIR/Widget/OpenQuotaWidget.entitlements"; do
    grep -q "<string>$expected</string>" "$ent" || { echo "$ent does not list $expected" >&2; exit 1; }
  done
  while IFS= read -r bin; do
    bad="$(grep -a -o 'group\.com\.[a-z0-9.]*openquota' "$bin" | sort -u | grep -v -x -F "$expected" || true)"
    [[ -z "$bad" ]] || { echo "$bin uses $bad but the entitlements use $expected; delete $DERIVED and rebuild." >&2; exit 1; }
  done < <(find "$app" -type f \( -name OpenQuotaiOS -o -name '*.debug.dylib' -o -name OpenQuotaWidget \))
}

"$ROOT/script/ios_sync_icons.sh"
cd "$IOS_DIR"
xcodegen generate --quiet

if [[ "$mode" == "simulator" ]]; then
  udid="$(xcrun simctl list devices available | awk -v n="$sim_name" 'index($0, n " (") { match($0, /[0-9A-F-]{36}/); print substr($0, RSTART, RLENGTH); exit }')"
  [[ -n "$udid" ]] || { echo "No simulator named '$sim_name'" >&2; exit 1; }
  xcodebuild -project OpenQuotaiOS.xcodeproj -scheme OpenQuotaiOS -configuration Debug \
    -destination "id=$udid" -derivedDataPath "$DERIVED" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build -quiet
  app="$DERIVED/Build/Products/Debug-iphonesimulator/OpenQuotaiOS.app"
  verify_app_group "$app"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl install "$udid" "$app"
  xcrun simctl launch "$udid" "$BUNDLE_ID"
  echo "Launched on $sim_name ($udid)"
  exit 0
fi

destination="id=$DEVICE"
[[ "$mode" == "build" ]] && destination="generic/platform=iOS"
xcodebuild -project OpenQuotaiOS.xcodeproj -scheme OpenQuotaiOS -configuration Debug \
  -destination "$destination" -derivedDataPath "$DERIVED" \
  DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates build -quiet
app="$DERIVED/Build/Products/Debug-iphoneos/OpenQuotaiOS.app"
verify_app_group "$app"
echo "Built: $app"
[[ "$mode" == "build" ]] && exit 0

xcrun devicectl device install app --device "$DEVICE" "$app"
echo "Installed. On the iPhone, trust the developer once: Settings > General > VPN & Device Management."
