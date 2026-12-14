#!/bin/zsh
# Publishes a new Glade version: build, notarize, DMG, Sparkle appcast, GitHub release.
#   scripts/release.sh 1.1 "Co się zmieniło"
# Needs (once): the notary profile `glade` (see scripts/notarize.sh) and the Sparkle
# signing key in the keychain (created by generate_keys on the first setup).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=${1:?Podaj wersję, np. 1.1}
NOTES=${2:-"Glade $VERSION"}
REPO=woreczko/glade
BIN=build/dd/SourcePackages/artifacts/sparkle/Sparkle/bin

# Nothing goes out if the layout or search tests fail.
./scripts/test.sh

# Version: marketing = given, build number = commit count (always grows).
BUILD=$(git rev-list --count HEAD)
sed -i '' -E "s/MARKETING_VERSION: \"[^\"]*\"/MARKETING_VERSION: \"$VERSION\"/; s/CURRENT_PROJECT_VERSION: \"[^\"]*\"/CURRENT_PROJECT_VERSION: \"$BUILD\"/" project.yml
xcodegen generate --quiet

# Notarization through the Apple account signed in to Xcode: no passwords, no profiles.
echo "==> Archiwum i wysyłka do Apple"
OUT=build/release; rm -rf $OUT build/Glade.xcarchive; mkdir -p $OUT
xcodebuild archive -project Glade.xcodeproj -scheme Glade -configuration Release \
  -archivePath build/Glade.xcarchive -derivedDataPath build/dd -quiet
xcodebuild -exportArchive -archivePath build/Glade.xcarchive -exportOptionsPlist scripts/export-notarize.plist \
  -exportPath $OUT/upload -allowProvisioningUpdates -quiet
echo "==> Czekam na notaryzację"
for i in {1..60}; do
  sleep 20
  xcodebuild -exportNotarizedApp -archivePath build/Glade.xcarchive -exportPath $OUT/app >/dev/null 2>&1 && break
done
[[ -d $OUT/app/Glade.app ]] || { echo "Notaryzacja nie skończyła się w 20 minut"; exit 1; }
xcrun stapler validate $OUT/app/Glade.app

echo "==> DMG"
mkdir -p $OUT/dmg && cp -R $OUT/app/Glade.app $OUT/dmg/
ln -s /Applications $OUT/dmg/Applications
hdiutil create -volname Glade -srcfolder $OUT/dmg -fs HFS+ -format UDZO -ov $OUT/Glade.dmg -quiet
rm -rf $OUT/dmg

echo "==> Appcast"
mkdir -p $OUT/feed && cp $OUT/Glade.dmg $OUT/feed/
print -r -- "$NOTES" > $OUT/feed/Glade.md
$BIN/generate_appcast --download-url-prefix "https://github.com/$REPO/releases/download/v$VERSION/" \
  --embed-release-notes $OUT/feed
cp $OUT/feed/appcast.xml $OUT/

echo "==> GitHub"
git add project.yml && git commit -q -m "Wersja $VERSION" || true
git tag -f "v$VERSION" && git push -q && git push -q -f --tags
gh release create "v$VERSION" $OUT/Glade.dmg $OUT/appcast.xml --repo $REPO --title "Glade $VERSION" --notes "$NOTES"
echo "==> Gotowe: https://github.com/$REPO/releases/latest/download/Glade.dmg"
