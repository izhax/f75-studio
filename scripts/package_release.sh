#!/bin/bash
# Builds the app and packages it for a GitHub release: dist/F75-Studio-<version>.zip plus its SHA-256.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
swift package clean
./build_app.sh

mkdir -p dist
ZIP="dist/F75-Studio-$VERSION.zip"
rm -f "$ZIP"
# ditto keeps the bundle's signature and metadata intact, unlike plain zip.
ditto -c -k --sequesterRsrc --keepParent "build/F75 Studio.app" "$ZIP"
(cd dist && shasum -a 256 "F75-Studio-$VERSION.zip" > "F75-Studio-$VERSION.zip.sha256")

echo ""
echo "Release files:"
ls -l dist/
cat "dist/F75-Studio-$VERSION.zip.sha256"
