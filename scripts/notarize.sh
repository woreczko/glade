#!/bin/zsh
# Optional: notarize Glade so it opens without warnings on another Mac
# (e.g. after sending it by AirDrop). Not needed on the Mac that built it.
#
# One-time setup, done by you in Terminal (the password stays in your keychain):
#   xcrun notarytool store-credentials glade --apple-id <your Apple ID> --team-id 4DC4AWC7LX
#   (it asks for an app-specific password from appleid.apple.com)
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d build/Glade.app ]] || scripts/build.sh

ditto -c -k --keepParent build/Glade.app build/Glade.zip
xcrun notarytool submit build/Glade.zip --keychain-profile glade --wait
xcrun stapler staple build/Glade.app
ditto -c -k --keepParent build/Glade.app build/Glade.zip
echo "==> Notaryzowana: build/Glade.app (i build/Glade.zip do wysłania)"
