#!/bin/bash
# Builds "F75 Studio.app" into ./build. Needs Xcode or the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v swift >/dev/null 2>&1; then
    echo "Swift not found. Install the tools with: xcode-select --install"
    exit 1
fi

echo "Compiling..."
swift build -c release

APP="build/F75 Studio.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/F75Studio" "$APP/Contents/MacOS/F75Studio"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature so macOS can track permissions for the app.
codesign --force --deep --sign - "$APP"

echo ""
echo "Built: $APP"
echo "Move it to /Applications, then open it."
