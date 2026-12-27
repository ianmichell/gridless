#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product GridLessApp -Xswiftc -warnings-as-errors
bundle=".build/GridLess.app"
icons=".build/GridLess.iconset"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$icons"
cp Operations/GridLess-Info.plist "$bundle/Contents/Info.plist"
plutil -lint "$bundle/Contents/Info.plist"
install -m 755 .build/release/GridLessApp "$bundle/Contents/MacOS/GridLessApp"
swift Operations/Icon.swift "$icons"
iconutil -c icns "$icons" -o "$bundle/Contents/Resources/GridLess.icns"
codesign --force --sign - "$bundle"
codesign --verify --strict "$bundle"
echo "Built $bundle"
