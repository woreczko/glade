# Glade

The classic Launchpad, back on macOS 26 and later. Free, open source.
Klasyczny Launchpad z powrotem na macOS 26 i nowszym. Za darmo.

**[Download Glade / Pobierz Glade](https://github.com/woreczko/glade/releases/latest/download/Glade.dmg)**: open the DMG and drag Glade to Applications. Updates install themselves.

## Features
- Full-screen grid of all apps with pages, folders, drag and drop, and search as you type
- Background from your own desktop wallpaper (Aerials included), blurred
- F4 key, your own shortcut, or a hot corner
- Full screen or window mode; light, dark, or system theme
- Sorting by name, date added, last opened, or most used
- Hidden apps, extra app folders, layout backup
- English and Polish

## How to use
- **Open:** F4, the menu bar icon, or your shortcut. **Close:** Esc or click an empty spot.
- **Pages:** swipe with two fingers, use the scroll wheel, or ← →. ⌘↑ / ⌘↓ jump to the first and last page.
- **Search:** just type. Arrows pick an app, Return opens it.
- **Arrange:** drag an icon; drop it on another to make a folder.
- **Uninstall:** hold Option and click ×.
- **Settings:** ⌘, or the ⋯ button next to the search field.

## Build
Needs Xcode and [xcodegen](https://github.com/yonaskolb/XcodeGen).
```bash
scripts/build.sh --install
```
Signing uses a Developer ID certificate; change `DEVELOPMENT_TEAM` in `project.yml` to build under your own team.
