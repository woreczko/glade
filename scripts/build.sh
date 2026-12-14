#!/bin/zsh
# Builds Glade.app signed with our Developer ID.
#   scripts/build.sh            -> build only (build/Glade.app)
#   scripts/build.sh --install  -> build, copy to /Applications and start it
set -euo pipefail
cd "$(dirname "$0")/.."

ICONSET=Glade/Assets.xcassets/AppIcon.appiconset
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
xcodebuild -project Glade.xcodeproj -scheme Glade -configuration Release \
  -derivedDataPath build/dd build -quiet

APP=build/dd/Build/Products/Release/Glade.app
rm -rf build/Glade.app
cp -R "$APP" build/Glade.app
codesign --verify --deep --strict build/Glade.app
echo "==> Gotowe: build/Glade.app"
codesign -dv build/Glade.app 2>&1 | grep -E "Authority=Developer|TeamIdentifier" || true

if [[ "${1:-}" == "--install" ]]; then
  echo "==> Instaluję do /Applications"
  pkill -x Glade 2>/dev/null && sleep 0.5 || true
  rm -rf /Applications/Glade.app
  cp -R build/Glade.app /Applications/Glade.app
  open /Applications/Glade.app
fi
