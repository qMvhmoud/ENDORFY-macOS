#!/bin/bash
# Builds ENDORFY.app (release) into ./build.
#   UNIVERSAL=1      build for both arm64 and x86_64
#   SIGN_IDENTITY=…  sign with a stable identity, so the Input Monitoring permission survives rebuilds
#                    (ad-hoc signing otherwise)
set -euo pipefail
cd "$(dirname "$0")"
ARCHS=()
if [ "${UNIVERSAL:-0}" = 1 ]; then ARCHS=(--arch arm64 --arch x86_64); fi
swift build -c release --product ENDORFY ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release --product ENDORFY ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/ENDORFY"
APP=build/ENDORFY.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ENDORFY"
cp -R Sources/ENDORFY/Resources "$APP/Contents/Resources/Resources"
cp Support/Info.plist "$APP/Contents/Info.plist"
if [ -f Support/AppIcon.icns ]; then cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
find "$APP" -name .DS_Store -delete
codesign --force --deep --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
echo "Built $APP"
