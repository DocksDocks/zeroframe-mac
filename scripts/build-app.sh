#!/bin/bash
# Builds Zeroframe.app from the source in this folder.
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Zeroframe.app"
swift build -c release
version="$(.build/release/zeroframe --version)"

mkdir -p "$app/Contents/"{MacOS,Helpers,Resources}
cp .build/release/ZeroframeApp "$app/Contents/MacOS/Zeroframe"
cp .build/release/zeroframe "$app/Contents/Helpers/"
cp App/AppIcon.icns "$app/Contents/Resources/"
cp App/Info.plist "$app/Contents/"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"

# Apple silicon runs only signed programs. "-" signs for this Mac, without an Apple account.
codesign --force --sign - "$app/Contents/Helpers/zeroframe"
codesign --force --sign - "$app"
echo "Built $app ($version). Open it with: open $app"
