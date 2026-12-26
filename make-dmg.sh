#!/bin/bash
# Builds a universal ENDORFY.app and packages it as build/ENDORFY-macOS-<version>.dmg
# with the usual drag-to-Applications layout.
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Support/Info.plist)
UNIVERSAL=1 ./build-app.sh
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R build/ENDORFY.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="build/ENDORFY-macOS-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "ENDORFY $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
echo "Built $DMG"
shasum -a 256 "$DMG"
