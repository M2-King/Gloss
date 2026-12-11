#!/bin/bash
# Boot an iPhone 17 Pro, then a 13-inch iPad Pro simulator (one at a time; booting
# both at once is very slow on CI runners), launch the app once per screen with
# DEBUG launch arguments, and save a PNG of each.
#   scripts/ci/screenshots.sh <path to Gloss.app> <output dir>
set -uo pipefail
APP="$1"
OUT="$2"
BUNDLE_ID="${BUNDLE_ID:-io.github.m2king.Gloss}"
SCREENS=(today search word saved review)
mkdir -p "$OUT"

log() { echo "[$(date -u +%H:%M:%S)] $*"; }

# Run a command, killing it after $1 seconds.
with_timeout() {
  local secs=$1
  shift
  "$@" &
  local pid=$!
  ( sleep "$secs"; kill -9 "$pid" 2>/dev/null && echo "timed out after ${secs}s: $*" ) &
  local watcher=$!
  wait "$pid"
  local rc=$?
  kill "$watcher" 2>/dev/null
  wait "$watcher" 2>/dev/null
  return $rc
}

runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
rts = [r for r in json.load(sys.stdin)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]]
rts.sort(key=lambda r: [int(x) for x in r["version"].split(".")])
print(rts[-1]["identifier"])')
log "Runtime: $runtime"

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

shoot() {  # $1 udid, $2 file name, rest = launch arguments
  local udid="$1" name="$2"
  shift 2
  with_timeout 60 xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" "$@" >/dev/null
  sleep 4
  with_timeout 60 xcrun simctl io "$udid" screenshot --type=png "$OUT/$name.png" >/dev/null 2>&1
  log "  $name"
}

capture() {  # $1 = file prefix, $2 = udid
  local prefix="$1" udid="$2"
  log "$prefix: booting $udid"
  xcrun simctl boot "$udid" 2>/dev/null || true
  with_timeout 900 xcrun simctl bootstatus "$udid" -b >/dev/null
  log "$prefix: booted, installing"
  with_timeout 300 xcrun simctl install "$udid" "$APP"
  with_timeout 60 xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged \
    --batteryLevel 100 --wifiBars 3 || true
  log "$prefix: warm-up launch"
  with_timeout 120 xcrun simctl launch "$udid" "$BUNDLE_ID" -screen today -appearance light >/dev/null
  sleep 8
  for screen in "${SCREENS[@]}"; do
    for appearance in light dark; do
      shoot "$udid" "$prefix-$screen-$appearance" -screen "$screen" -appearance "$appearance"
    done
    shoot "$udid" "$prefix-$screen-largetext" -screen "$screen" -appearance light -largeText
  done
  xcrun simctl shutdown "$udid" || true
}

IPHONE=$(device 'iPhone 17 Pro' 'com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro')
IPAD=$(device 'iPad Pro 13-inch.*' 'com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB')
log "iPhone: $IPHONE  iPad: $IPAD"

capture iphone "$IPHONE"
capture ipad "$IPAD"

ls -la "$OUT"
count=$(ls "$OUT"/*.png 2>/dev/null | wc -l)
log "$count screenshots"
[ "$count" -gt 0 ]
