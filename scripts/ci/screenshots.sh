#!/bin/bash
# Boot an iPhone 17 Pro, then a 13-inch iPad Pro simulator (one at a time; booting
# both at once is very slow on CI runners), launch the app once per screen with
# DEBUG launch arguments, and save a PNG of each.
#
#   scripts/ci/screenshots.sh <Gloss.app> <output dir> [<.xctestrun file>]
#
# Each capture waits for the app's ready marker (tmp/gloss-ready in its data
# container, written once the screen shows its data). The output folder is
# emptied first, so nothing from an older run is ever reused.
#
# With an .xctestrun file, the UI test GlossUITests/TabBarDragTests also runs on
# each device: it long-presses Today, slides halfway to Saved and holds, and the
# script captures the lens during the hold. Then it checks that dragging all
# the way to Saved switches tabs. The unit tests (GlossTests) run on the iPhone;
# if they fail, the script still captures everything, then exits with an error.
set -uo pipefail
APP="$1"
OUT="$2"
XCTESTRUN="${3:-}"
BUNDLE_ID="${BUNDLE_ID:-io.github.m2king.Gloss}"
RUNNER_ID="${RUNNER_ID:-io.github.m2king.GlossUITests.xctrunner}"
RESULTS="${RESULTS:-build/ui-results}"
SCREENS=(today search word saved review)

rm -rf "$OUT" "$RESULTS"
mkdir -p "$OUT/logs" "$RESULTS"
NOT_READY=()
DRAG_RESULTS=()
UNIT_RESULT="not run"
WAITED=0
LANDSCAPE=0
touch "$RESULTS/.start"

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

# Launch with the given arguments and wait (up to $2 seconds) for the ready marker.
# Prints how long it took; returns 1 if the marker never came.
launch_and_wait() {  # $1 udid, $2 timeout, rest = launch arguments
  local udid="$1" limit="$2"
  shift 2
  local data marker ticks=0
  data=$(xcrun simctl get_app_container "$udid" "$BUNDLE_ID" data 2>/dev/null || true)
  if [ -z "$data" ]; then
    echo "::warning::no data container for $BUNDLE_ID"
    with_timeout 60 xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" "$@" >/dev/null
    sleep 8
    return 1
  fi
  marker="$data/tmp/gloss-ready"
  rm -f "$marker"
  with_timeout 60 xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" "$@" >/dev/null
  while [ ! -f "$marker" ] && [ "$ticks" -lt $((limit * 5)) ]; do
    sleep 0.2
    ticks=$((ticks + 1))
  done
  WAITED=$((ticks / 5))
  [ -f "$marker" ]
}

shoot() {  # $1 udid, $2 file name, rest = launch arguments
  local udid="$1" name="$2"
  shift 2
  if launch_and_wait "$udid" 60 "$@"; then
    sleep 1
    log "  $name (ready after ${WAITED}s)"
  else
    NOT_READY+=("$name")
    echo "::warning::$name: the app never signalled it was ready"
  fi
  snap "$udid" "$name"
}

# Save a PNG of the screen. In landscape, turn it upright if the simulator
# returned it in the device's portrait pixel layout.
snap() {  # $1 udid, $2 file name
  local file="$OUT/$2.png"
  with_timeout 60 xcrun simctl io "$1" screenshot --type=png "$file" >/dev/null 2>&1
  if [ "$LANDSCAPE" = 1 ] && [ -f "$file" ]; then
    local w h
    w=$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')
    h=$(sips -g pixelHeight "$file" | awk '/pixelHeight/ {print $2}')
    if [ "${w:-0}" -lt "${h:-0}" ]; then
      sips -r 270 "$file" >/dev/null
    fi
  fi
}

# Turn the simulator with the DeviceOrientation UI test ($2 = testLandscape or testPortrait).
rotate() {  # $1 udid, $2 test
  if [ -z "$XCTESTRUN" ]; then
    return 1
  fi
  log "rotating: $2"
  if with_timeout 240 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$1" \
      -only-testing:"GlossUITests/DeviceOrientation/$2" -parallel-testing-enabled NO \
      -resultBundlePath "$RESULTS/$2.xcresult" > "$OUT/logs/$2.log" 2>&1; then
    rm -rf "$RESULTS/$2.xcresult"
    return 0
  fi
  echo "::warning::rotation ($2) failed"
  grep -E "error:|failed" "$OUT/logs/$2.log" | tail -10
  return 1
}

# The live drag test (see the header). $3 = capture name prefix, rest = appearances.
drag_test() {  # $1 = device prefix, $2 = udid, $3 = capture name, $4… = light/dark
  local prefix="$1" udid="$2" name="$3"
  shift 3
  if [ -z "$XCTESTRUN" ]; then
    log "$prefix: no .xctestrun, skipping the drag test"
    return
  fi
  for appearance in "$@"; do
    local shared="/tmp/gloss-ui/$prefix-$appearance"
    rm -rf "$shared"
    mkdir -p "$shared"
    log "$prefix: drag test, $appearance"
    TEST_RUNNER_GLOSS_APPEARANCE="$appearance" TEST_RUNNER_GLOSS_MARKER_DIR="$shared" \
      with_timeout 300 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$udid" \
        -only-testing:GlossUITests/TabBarDragTests/testLensFollowsTheFinger \
        -parallel-testing-enabled NO \
        -resultBundlePath "$RESULTS/drag-$prefix-$appearance.xcresult" \
        > "$OUT/logs/drag-$prefix-$appearance.log" 2>&1 &
    local pid=$! ticks=0 found=""
    while [ -z "$found" ] && [ "$ticks" -lt 1500 ] && kill -0 "$pid" 2>/dev/null; do
      if [ -f "$shared/drag-$appearance.started" ]; then
        found="$shared"
      else
        local runner
        runner=$(xcrun simctl get_app_container "$udid" "$RUNNER_ID" data 2>/dev/null || true)
        if [ -n "$runner" ] && [ -f "$runner/tmp/drag-$appearance.started" ]; then
          found="$runner/tmp"
        fi
      fi
      [ -z "$found" ] && sleep 0.2
      ticks=$((ticks + 1))
    done
    if [ -n "$found" ]; then
      # Press 0.6 s + slide 0.6 s, then an 8 s hold: capture inside the hold.
      sleep 3.5
      snap "$udid" "$name-$appearance"
      log "  $name-$appearance (lens held halfway)"
    else
      echo "::warning::$prefix ($appearance): the drag test never reached the gesture"
    fi
    wait "$pid"
    local rc=$?
    if [ "$rc" -eq 0 ]; then
      DRAG_RESULTS+=("$prefix $appearance: passed")
      log "  drag test passed"
      rm -rf "$RESULTS/drag-$prefix-$appearance.xcresult"
    else
      DRAG_RESULTS+=("$prefix $appearance: FAILED (exit $rc)")
      echo "::warning::$prefix drag test ($appearance) failed with exit $rc"
      grep -E "error:|failed|XCTAssert|Test Case" "$OUT/logs/drag-$prefix-$appearance.log" | tail -20
      # Keep any crash report of the app for diagnosis.
      find "$HOME/Library/Logs/DiagnosticReports" -name 'Gloss*' -newer "$RESULTS/.start" \
        -exec cp {} "$OUT/logs/" \; 2>/dev/null
    fi
    rm -f "$found/drag-$appearance.started" 2>/dev/null
  done
}

# Xcode's accessibility audit (GlossUITests/AccessibilityAuditTests) on every
# screen; the findings are saved as accessibility-audit.txt next to the captures.
audit_test() {  # $1 = udid
  local udid="$1" shared="/tmp/gloss-ui/audit"
  if [ -z "$XCTESTRUN" ]; then
    return
  fi
  rm -rf "$shared"
  mkdir -p "$shared"
  log "accessibility audit"
  TEST_RUNNER_GLOSS_AUDIT_DIR="$shared" \
    with_timeout 420 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$udid" \
      -only-testing:GlossUITests/AccessibilityAuditTests/testAuditEveryScreen \
      -parallel-testing-enabled NO \
      -resultBundlePath "$RESULTS/audit.xcresult" > "$OUT/logs/audit.log" 2>&1
  local rc=$?
  local report="$shared/accessibility-audit.txt"
  if [ ! -f "$report" ]; then
    local runner
    runner=$(xcrun simctl get_app_container "$udid" "$RUNNER_ID" data 2>/dev/null || true)
    [ -n "$runner" ] && report="$runner/tmp/accessibility-audit.txt"
  fi
  if [ -f "$report" ]; then
    cp "$report" "$OUT/accessibility-audit.txt"
    grep -E "finding" "$OUT/accessibility-audit.txt"
  else
    echo "::warning::no accessibility audit report (exit $rc)"
    grep -E "error:|failed" "$OUT/logs/audit.log" | tail -10
  fi
  [ "$rc" -eq 0 ] && rm -rf "$RESULTS/audit.xcresult"
}

# Unit tests (GlossTests, Swift Testing); the result list is saved as unit-tests.txt.
unit_tests() {  # $1 = udid
  local udid="$1"
  if [ -z "$XCTESTRUN" ]; then
    return
  fi
  log "unit tests"
  if with_timeout 300 xcodebuild test-without-building -xctestrun "$XCTESTRUN" -destination "id=$udid" \
      -only-testing:GlossTests -parallel-testing-enabled NO \
      -resultBundlePath "$RESULTS/unit-tests.xcresult" > "$OUT/logs/unit-tests.log" 2>&1; then
    UNIT_RESULT="passed"
    rm -rf "$RESULTS/unit-tests.xcresult"
  else
    UNIT_RESULT="FAILED"
    echo "::error::unit tests failed"
  fi
  # Swift Testing's lines: "Test x() passed", "Test x() recorded an issue", "Test run with …".
  # (The app host's own CoreData log lines also contain "error:"; leave them out.)
  grep -E "Test .*(passed|failed|recorded an issue)|Test run with|Expectation failed|error:" \
    "$OUT/logs/unit-tests.log" | grep -v "CoreData" | tail -80 > "$OUT/unit-tests.txt"
  log "  unit tests: $UNIT_RESULT"
  tail -5 "$OUT/unit-tests.txt"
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
  launch_and_wait "$udid" 180 -screen today -appearance light || echo "::warning::warm-up launch never got ready"
  if [ "$prefix" = "ipad" ]; then
    # The iPad design is landscape.
    rotate "$udid" testLandscape && LANDSCAPE=1
  fi
  for screen in "${SCREENS[@]}"; do
    for appearance in light dark; do
      shoot "$udid" "$prefix-$screen-$appearance" -screen "$screen" -appearance "$appearance"
    done
    # Largest text: every screen on both devices.
    shoot "$udid" "$prefix-$screen-largetext" -screen "$screen" -appearance light -largeText
  done
  # Phrase search with the meaning card. The simulator has no Apple Intelligence
  # model: -fmMock gives fixed answers, -fmUnavailable the fallback line, and
  # "break the ice" (a dictionary entry) the dictionary card with no model.
  for appearance in light dark; do
    shoot "$udid" "$prefix-phrase-ai-$appearance" -screen search -query "occasional showers" -appearance "$appearance" -fmMock
    shoot "$udid" "$prefix-context-$appearance" -screen context -appearance "$appearance" -fmMock
    shoot "$udid" "$prefix-phrase-off-$appearance" -screen search -query "occasional showers" -appearance "$appearance" -fmUnavailable
    shoot "$udid" "$prefix-phrase-dict-$appearance" -screen search -query "break the ice" -appearance "$appearance"
  done
  if [ "$prefix" = "iphone" ]; then
    # Idioms brought back in data-v2: each one's word page and its phrase search
    # (the DICTIONARY card).
    for idiom in "kick the bucket" "spill the beans" "when pigs fly" "turn a blind eye" "at the end of the day"; do
      slug=$(echo "$idiom" | tr ' ' '-')
      shoot "$udid" "iphone-idiom-$slug-word" -screen word -word "$idiom" -appearance light
      shoot "$udid" "iphone-idiom-$slug-search" -screen search -query "$idiom" -appearance light
    done
  fi
  if [ "$prefix" = "ipad" ]; then
    # Gloss's own iPad tab bar: -dragDemo freezes the lens halfway between Today and Saved.
    for appearance in light dark; do
      shoot "$udid" "ipad-dragdemo-$appearance" -screen today -appearance "$appearance" -dragDemo
    done
    # The live test checks the gesture works; once is enough (the frozen
    # -dragDemo captures above show both appearances).
    drag_test ipad "$udid" ipad-draglive light
    # Portrait: the word card's halves stack and the bottom cards wrap.
    if [ "$LANDSCAPE" = 1 ] && rotate "$udid" testPortrait; then
      LANDSCAPE=0
      for appearance in light dark; do
        shoot "$udid" "ipad-word-portrait-$appearance" -screen word -appearance "$appearance"
      done
    fi
  else
    # iPhone uses the system tab bar, whose lens can't be frozen from code, so
    # its "drag demo" capture comes from the live drag test.
    drag_test iphone "$udid" iphone-dragdemo light dark
    audit_test "$udid"
    unit_tests "$udid"
  fi
  xcrun simctl shutdown "$udid" || true
}

IPHONE=$(device 'iPhone 17 Pro' 'com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro')
IPAD=$(device 'iPad Pro 13-inch.*' 'com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB')
log "iPhone: $IPHONE  iPad: $IPAD"

capture iphone "$IPHONE"
capture ipad "$IPAD"

{
  echo "Captures: $(ls "$OUT"/*.png 2>/dev/null | wc -l | tr -d ' ')"
  echo "Not ready (captured without the marker): ${NOT_READY[*]:-none}"
  echo "Unit tests: $UNIT_RESULT"
  echo "Drag test:"
  for line in "${DRAG_RESULTS[@]:-}"; do echo "  $line"; done
} | tee "$OUT/summary.txt"

count=$(ls "$OUT"/*.png 2>/dev/null | wc -l)
[ "$count" -gt 0 ] && [ "$UNIT_RESULT" != "FAILED" ]
