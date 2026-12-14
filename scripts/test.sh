#!/bin/zsh
# Runs the unit tests (layout, folders, search). The release script runs them first too.
#   scripts/test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
# Signing is off for tests: the test bundle must load into an ad-hoc signed app.
xcodebuild test -project Glade.xcodeproj -scheme Glade -configuration Debug \
  -derivedDataPath build/dd-test -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO -quiet
echo "==> Testy przeszły"
