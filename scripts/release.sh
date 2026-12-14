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

# Version: marketing = given, build number = commit count (always grows).
BUILD=$(git rev-list --count HEAD)
sed -i '' -E "s/MARKETING_VERSION: \"[^\"]*\"/MARKETING_VERSION: \"$VERSION\"/; s/CURRENT_PROJECT_VERSION: \"[^\"]*\"/CURRENT_PROJECT_VERSION: \"$BUILD\"/" project.yml
scripts/build.sh

echo "==> DMG"
OUT=build/release; rm -rf $OUT; mkdir -p $OUT/dmg
cp -R build/Glade.app $OUT/dmg/
ln -s /Applications $OUT/dmg/Applications
hdiutil create -volname Glade -srcfolder $OUT/dmg -fs HFS+ -format UDZO -ov $OUT/Glade.dmg -quiet
codesign --sign "Developer ID Application" --timestamp $OUT/Glade.dmg
rm -rf $OUT/dmg

# Notarization only if the profile exists; without it the build is still signed with our Developer ID.
if xcrun notarytool history --keychain-profile glade >/dev/null 2>&1; then
  echo "==> Notaryzacja"
  xcrun notarytool submit $OUT/Glade.dmg --keychain-profile glade --wait
  xcrun stapler staple $OUT/Glade.dmg
else
  echo "==> Bez notaryzacji (brak profilu glade)"
fi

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
