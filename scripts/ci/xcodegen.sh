#!/bin/bash
# Install a pinned XcodeGen and generate Gloss.xcodeproj from project.yml.
set -euo pipefail
version="${XCODEGEN_VERSION:-2.48.0}"
tmp=$(mktemp -d)
curl -sSL -o "$tmp/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/${version}/xcodegen.zip"
unzip -q "$tmp/xcodegen.zip" -d "$tmp"
"$tmp/xcodegen/bin/xcodegen" --version
"$tmp/xcodegen/bin/xcodegen" generate --spec project.yml
