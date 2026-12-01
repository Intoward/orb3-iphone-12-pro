#!/bin/sh
# Renders the app icon, a mascot mood sheet and the README banner from the app's SwiftUI drawing code.
# Usage: Tools/IconRenderer/render.sh [output-dir]
# Default output: iOS/ORB3iOS/Resources/Assets.xcassets/AppIcon.appiconset and docs/
set -eu
cd "$(dirname "$0")/../.."
UI=iOS/ORB3iOS/UI
BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT

swiftc -parse-as-library -O -o "$BUILD/icon-renderer" \
  Tools/IconRenderer/main.swift Tools/IconRenderer/BannerView.swift "$UI/Theme.swift" "$UI/ToastMascot.swift" "$UI/AppIconView.swift"

OUT=${1:-$BUILD}
"$BUILD/icon-renderer" "$OUT"
if [ $# -eq 0 ]; then
  cp "$BUILD/AppIcon-1024.png" iOS/ORB3iOS/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
  mkdir -p docs
  cp "$BUILD/mascot-moods.png" docs/mascot-moods.png
  cp "$BUILD/AppIcon-1024.png" docs/app-icon.png
  cp "$BUILD/banner.png" docs/banner.png
  echo "updated the asset catalog and docs/"
fi
