# Polana

Our own Launchpad replacement for macOS 26+ (personal use, not distributed). SwiftUI + AppKit, agent app (LSUIElement) with a menu bar icon.

- Build: `scripts/build.sh` (add `--install` to copy into /Applications and start it). The Xcode project is generated from `project.yml` by xcodegen; don't edit `Polana.xcodeproj` by hand.
- Signing: Developer ID Application, team 4DC4AWC7LX, hardened runtime. Builds are signed from the start; never plan an unsigned workflow.
- Notarization (only for sending to another Mac): `scripts/notarize.sh`, keychain profile `polana`. The user creates the profile; never handle their password.
- Saved state: `~/Library/Application Support/Polana/layout.json` (icon order + hidden apps); settings in UserDefaults `pl.polana.Polana`.
- UI language: Polish.
- Not done yet: folders, the physical Launchpad/F4 key without fn (needs an event tap + Accessibility), hot corner, pinch gesture.
