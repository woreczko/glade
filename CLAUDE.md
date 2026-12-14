# Glade

Our own Launchpad replacement for macOS 26+ (public on GitHub: woreczko/glade; releases via scripts/release.sh with Sparkle updates). SwiftUI + AppKit, agent app (LSUIElement) with a menu bar icon.

- Build: `scripts/build.sh` (add `--install` to copy into /Applications and start it). The Xcode project is generated from `project.yml` by xcodegen; don't edit `Glade.xcodeproj` by hand.
- Signing: Developer ID Application, team 4DC4AWC7LX, hardened runtime. Builds are signed from the start; never plan an unsigned workflow.
- Notarization (only for sending to another Mac): `scripts/notarize.sh`, keychain profile `glade`. The user creates the profile; never handle their password.
- Saved state: `~/Library/Application Support/Glade/layout.json` (icon order + hidden apps); settings in UserDefaults `pl.glade.Glade`.
- UI language: Polish keys, English in en.lproj/Localizable.strings; wrap UI text in L("…").
