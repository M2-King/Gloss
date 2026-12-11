#!/bin/bash
# Use the newest Xcode installed on the runner.
set -euo pipefail
latest=$(ls -d /Applications/Xcode_*.app 2>/dev/null | grep -v -i beta | sort -V | tail -1 || true)
if [ -n "$latest" ]; then
  sudo xcode-select -s "$latest/Contents/Developer"
fi
xcodebuild -version
xcrun simctl list runtimes | grep -i ios || true
