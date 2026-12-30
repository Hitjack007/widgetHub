<p align="center"><img src="design/icon.png" width="128" alt="widgetHub icon"></p>

# widgetHub

Small, useful macOS widgets. The first one is **Shortcut Shelf**: your shortcuts as compact desktop tiles, four to a row, that run in the background when you click them.

The built-in Shortcuts widget gives each shortcut a big square. Shortcut Shelf fits them in like the Batteries widget does, so a medium widget holds four instead of two.

---

## Features

- **Compact tiles**: 4 in a small widget (2×2), 4 in a row in a medium widget, 12 in a large and 24 in an extra large
- **Your real icons**: each tile uses the shortcut's own icon and colour from Shortcuts
- **Runs in the background**: clicking a tile runs the shortcut without opening the Shortcuts app or anything else on screen
- **Pick shortcuts per widget**: right-click the widget, choose **Edit Widget** and search your library
- **Stays out of the way**: no Dock icon, and the menu bar icon can be turned off. widgetHub can run with no visible UI at all
- **Private**: everything stays on your Mac. No accounts, no network, no analytics

---

## Requirements

- macOS **27** or later

---

## Installation

### Option 1: Download

1. Download **widgetHub-x.x.dmg** from the [Releases](https://github.com/Hitjack007/widgetHub/releases/latest) page
2. Open the DMG and drag **widgetHub** to your Applications folder
3. Open widgetHub. It's notarised by Apple, so it opens without any security workaround

### Option 2: Homebrew

```bash
brew install --cask hitjack007/widgethub/widgethub
```

---

## Setup

1. Open widgetHub and click **Allow** to show your shortcuts' icons. macOS asks once for permission to read from Shortcuts
2. Right-click the desktop and choose **Edit Widgets**
3. Search for **widgetHub** and drag **Shortcut Shelf** onto the desktop
4. Right-click the widget, choose **Edit Widget** and pick your shortcuts

To get back to the widgetHub window later, open it from Spotlight or Finder, or use the menu bar icon if it's turned on.

---

## How it works

macOS doesn't let a widget run a shortcut directly, so a click on a tile is handed to the widgetHub app, which runs it with the `shortcuts` command-line tool built into macOS. If widgetHub isn't running, macOS starts it in the background for the click. Shortcuts that ask for input may not behave well, since there's no window for them to ask in.

Icons come from Shortcuts' own scripting interface, through the background "Shortcuts Events" process, and are cached on your Mac for the widget.

---

## Building from source

Open `widgetHub.xcodeproj` in Xcode and run the **widgetHub** scheme. Releases are built with `./release.sh <version> "<notes>"`, which archives, signs with Developer ID, notarises, makes the DMG and updates the Homebrew cask.
