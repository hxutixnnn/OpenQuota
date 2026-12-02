#!/usr/bin/env bash
# Builds the OpenQuota iPhone app + widget with the free Personal Team and installs it.
#   script/ios_install.sh                     build, sign, install on the paired iPhone
#   script/ios_install.sh --build-only        build and sign only
#   script/ios_install.sh --simulator [name]  build, install and launch in the iOS Simulator
# Free-team installs expire after 7 days; re-run this script to renew.
set -euo pipefail

TEAM="${OPENQUOTA_IOS_TEAM:-4NJ55F27KR}"
DEVICE="${OPENQUOTA_IOS_DEVICE:-00008140-001129A60E42801C}"
BUNDLE_ID="com.nnnghia98.openquota.ios"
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

cd "$IOS_DIR"
xcodegen generate --quiet

if [[ "$mode" == "simulator" ]]; then
  udid="$(xcrun simctl list devices available | awk -v n="$sim_name" 'index($0, n " (") { match($0, /[0-9A-F-]{36}/); print substr($0, RSTART, RLENGTH); exit }')"
  [[ -n "$udid" ]] || { echo "No simulator named '$sim_name'" >&2; exit 1; }
  xcodebuild -project OpenQuotaiOS.xcodeproj -scheme OpenQuotaiOS -configuration Debug \
    -destination "id=$udid" -derivedDataPath "$DERIVED" CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build -quiet
  app="$DERIVED/Build/Products/Debug-iphonesimulator/OpenQuotaiOS.app"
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
echo "Built: $app"
[[ "$mode" == "build" ]] && exit 0

xcrun devicectl device install app --device "$DEVICE" "$app"
echo "Installed. On the iPhone, trust the developer once: Settings > General > VPN & Device Management."
