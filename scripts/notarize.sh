#!/bin/zsh
# Optional: notarize Polana so it opens without warnings on another Mac
# (e.g. after sending it by AirDrop). Not needed on the Mac that built it.
#
# One-time setup, done by you in Terminal (the password stays in your keychain):
#   xcrun notarytool store-credentials polana --apple-id <your Apple ID> --team-id 4DC4AWC7LX
#   (it asks for an app-specific password from appleid.apple.com)
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d build/Polana.app ]] || scripts/build.sh

ditto -c -k --keepParent build/Polana.app build/Polana.zip
xcrun notarytool submit build/Polana.zip --keychain-profile polana --wait
xcrun stapler staple build/Polana.app
ditto -c -k --keepParent build/Polana.app build/Polana.zip
echo "==> Notaryzowana: build/Polana.app (i build/Polana.zip do wysłania)"
