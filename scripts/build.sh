#!/bin/zsh
# Builds Polana.app signed with our Developer ID.
#   scripts/build.sh            -> build only (build/Polana.app)
#   scripts/build.sh --install  -> build, copy to /Applications and start it
set -euo pipefail
cd "$(dirname "$0")/.."

ICONSET=Polana/Assets.xcassets/AppIcon.appiconset
if [[ ! -f $ICONSET/icon_512x512@2x.png ]]; then
  echo "==> Rysuję ikonę"
  mkdir -p $ICONSET
  swift scripts/make_icon.swift build/icon_1024.png 2>/dev/null || { mkdir -p build; swift scripts/make_icon.swift build/icon_1024.png; }
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon_1024.png --out $ICONSET/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) build/icon_1024.png --out $ICONSET/icon_${s}x${s}@2x.png >/dev/null
  done
fi

echo "==> Generuję projekt Xcode"
xcodegen generate --quiet

echo "==> Buduję (Release, Developer ID)"
xcodebuild -project Polana.xcodeproj -scheme Polana -configuration Release \
  -derivedDataPath build/dd build -quiet

APP=build/dd/Build/Products/Release/Polana.app
rm -rf build/Polana.app
cp -R "$APP" build/Polana.app
codesign --verify --deep --strict build/Polana.app
echo "==> Gotowe: build/Polana.app"
codesign -dv build/Polana.app 2>&1 | grep -E "Authority=Developer|TeamIdentifier" || true

if [[ "${1:-}" == "--install" ]]; then
  echo "==> Instaluję do /Applications"
  pkill -x Polana 2>/dev/null && sleep 0.5 || true
  rm -rf /Applications/Polana.app
  cp -R build/Polana.app /Applications/Polana.app
  open /Applications/Polana.app
fi
