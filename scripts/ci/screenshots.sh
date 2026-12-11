#!/bin/bash
# Boot an iPhone 17 Pro and a 13-inch iPad Pro simulator, launch the app once per
# screen with DEBUG launch arguments, and save a PNG of each.
#   scripts/ci/screenshots.sh <path to Gloss.app> <output dir>
set -euo pipefail
APP="$1"
OUT="$2"
BUNDLE_ID="${BUNDLE_ID:-io.github.m2king.Gloss}"
SCREENS=(today search word saved review)
mkdir -p "$OUT"

# Newest iOS runtime and the UDID of a device type on it (created if missing).
runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
rts = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]]
rts.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(rts[-1]["identifier"])')
echo "Runtime: $runtime"

device() {  # $1 = name pattern (regex), $2 = device type to create if missing
  local udid
  udid=$(xcrun simctl list devices -j | python3 -c '
import json, re, sys
data = json.load(sys.stdin)["devices"]
pattern, runtime = sys.argv[1], sys.argv[2]
for d in data.get(runtime, []):
    if d.get("isAvailable") and re.fullmatch(pattern, d["name"]):
        print(d["udid"]); break' "$1" "$runtime")
  if [ -z "$udid" ]; then
    udid=$(xcrun simctl create "Gloss $2" "$2" "$runtime")
  fi
  echo "$udid"
}

IPHONE=$(device 'iPhone 17 Pro' 'com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro')
IPAD=$(device 'iPad Pro 13-inch.*' 'com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB')
echo "iPhone: $IPHONE  iPad: $IPAD"

for udid in "$IPHONE" "$IPAD"; do
  xcrun simctl boot "$udid" || true
done
for udid in "$IPHONE" "$IPAD"; do
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiBars 3 || true
  xcrun simctl install "$udid" "$APP"
done

shoot() {  # $1 udid, $2 file name, rest = launch arguments
  local udid="$1" name="$2"
  shift 2
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  xcrun simctl launch "$udid" "$BUNDLE_ID" "$@" >/dev/null
  sleep 5
  xcrun simctl io "$udid" screenshot --type=png "$OUT/$name.png" >/dev/null
  echo "  $name"
}

# Warm-up launch (the first one is slow).
xcrun simctl launch "$IPHONE" "$BUNDLE_ID" -screen today -appearance light >/dev/null; sleep 8
xcrun simctl launch "$IPAD" "$BUNDLE_ID" -screen today -appearance light >/dev/null; sleep 8

for device in iphone ipad; do
  udid=$IPHONE; [ "$device" = ipad ] && udid=$IPAD
  echo "$device"
  for screen in "${SCREENS[@]}"; do
    for appearance in light dark; do
      shoot "$udid" "$device-$screen-$appearance" -screen "$screen" -appearance "$appearance"
    done
    shoot "$udid" "$device-$screen-largetext" -screen "$screen" -appearance light -largeText
  done
done

ls -la "$OUT"
