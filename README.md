# Retroachievements Rom Manager (RARM)

[![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android-blue)]()
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)
[![Built with Flutter](https://img.shields.io/badge/built%20with-Flutter-02569B?logo=flutter)](https://flutter.dev)

## 🎯 Overview

RARM helps you manage and clean up your ROM library. It scans your local ROMs, identifies each game and matches it against the RetroAchievements database to retrieve all the available metadata for it. In a way it acts like a RetroAchievements desktop and mobile client that points to your local files. You can see which games have achievements, how popular they are, and what you have already played. RetroAchievements turns out to be the most useful resource for pruning a collection. Built with Flutter, it runs natively on Windows and Android. Linux and macOS builds exist but are untested. iOS compiles, but there is no download for it yet. Testers are needed for these platforms. See [Platform Support](#-platform-support).

<p align="center">
  <img width="70%" alt="Retroachievements Rom Manager in action" src="docs/screenshots/v005/gifs/browse-a-system.gif" />
</p>

---

### What is RetroAchievements?

[RetroAchievements](https://retroachievements.org/) adds achievements to retro games played through supported emulators. Each game is identified by the hash of its file, and the site tracks the achievements you've earned per game.

---

## 🚀 Quick Start

### Prerequisites

- A free [RetroAchievements account](https://retroachievements.org/) and your **web API key** (found at [retroachievements.org/settings?tab=applications](https://retroachievements.org/settings?tab=applications)).
- A local library of ROMs you legally own.

### Installation

**Windows**: the easiest way to get started:

Grab the installer from the [latest release](https://github.com/GeorgeEnglezos/retroachievements-rom-manager/releases/latest)
and run it:

```
rarm-setup-vX.X.X.exe
```

**Other platforms**: download the latest build for your OS from
[Releases](https://github.com/GeorgeEnglezos/retroachievements-rom-manager/releases):

- **Windows (portable)**: `rarm-windows-vX.X.X.zip`
- **macOS**: `rarm-macos-vX.X.X.zip`
- **Linux (AppImage)**: `rarm-vX.X.X-x86_64.AppImage`
- **Linux (Flatpak)**: `rarm-vX.X.X-x86_64.flatpak`
- **Android**: `rarm-android-vX.X.X.apk`

#### Opening it on a Mac

Apple hasn't checked (notarized) this app, so macOS blocks it the first time. To open it:

1. Unzip `rarm-macos-vX.X.X.zip`, open `rarm.dmg`, drag the app to **Applications** and open it. Close the warning that appears.
2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
3. Press **Open Anyway** beside the message about rarm, then confirm.

You may have to do this again after an update. [Apple's guide](https://support.apple.com/en-us/102445) explains the warning.

### First Use

On first launch RARM opens a short setup wizard:

1. **Account**: enter your RetroAchievements **username** and **Web API key**, then hit **Verify** (**Get my API key** opens the right RA page)
2. **ROM folder**: pick the folder that holds all your roms; fix any console it guessed wrong, and untick any folder you don't want scanned and displayed in the app
3. **Style**: pick a theme, the UI scale, and Cleaning or Kiosk mode
4. **Scan**: start the first scan (or choose **Later** and scan from the home screen). The app hashes each ROM and matches it against RetroAchievements

Then start cleaning: browse by system with RetroAchievements counts on every game, and open the Cull deck to keep or bin.

That's it. Your collection is mapped to RetroAchievements and ready to prune.

---

## ✨ Key Features

- **🃏 Cull** - parse through your games, one game at a time, with all the available metadata on every card
- **🧹 Filters & Cleanup** - filter by system, achievement status, duplicates, region, etc. Flags duplicates and misfiled ROMs

- **💾 Storage View** - disk usage by system and game, plus how much converting to CHD or RVZ would save
- **🔍 Scanning & Hashing** - scans and identifies ROMs, then matches them against RetroAchievements
- **🏆 Achievement Data** - per-game achievements and your progress (casual/hardcore, points, last-played)
- **🎮 Extras** - RA-ranked "play next" picks, favorites, custom playlists, and launch ROMs into your emulator

---

## 🖼️ Screenshots

<div align="center">
  <img width="49%" alt="Home - jump back in, closest to mastery, recent unlocks" src="docs/screenshots/v005/01-home.png" />
  <img width="49%" alt="Library - your systems, favorites, and playlists" src="docs/screenshots/v005/02-library.png" />
</div>

<div align="center">
  <img width="49%" alt="System view - box art, achievement counts, region tags" src="docs/screenshots/v005/03d-folder-grid.png" />
  <img width="49%" alt="Game detail - badges, stats, and your progress" src="docs/screenshots/v005/04-game-detail.png" />
</div>

<div align="center">
  <img width="49%" alt="Play next - the most played games you own, by system" src="docs/screenshots/v005/05b-play-next-psx.png" />
  <img width="49%" alt="Storage - where your disk space went" src="docs/screenshots/v005/07-storage.png" />
</div>

<div align="center">
  <img width="49%" alt="Search - every system at once" src="docs/screenshots/v005/02i-search.png" />
  <img width="49%" alt="Settings - account, library, and scan filters" src="docs/screenshots/v005/09-settings-general.png" />
</div>

<div align="center">
  <img width="49%" alt="Dreamcast theme, the default" src="docs/screenshots/v005/12-theme-dreamcast.png" />
  <img width="49%" alt="Game Boy theme, one of 11" src="docs/screenshots/v005/12c-theme-gameboy.png" />
</div>

### 🎬 In action

<div align="center">
  <img width="55%" alt="Culling the collection" src="docs/screenshots/v005/gifs/cull-swipe.gif" />
  <br /><sub><b>Cull: keep or bin, one game at a time, with RetroAchievements data on every card</b></sub>
  <br /><br />
  <img width="55%" alt="First-run setup wizard" src="docs/screenshots/v005/gifs/setup-wizard.gif" />
  <br /><sub><b>Guided first-run setup</b></sub>
</div>

### 📱 On your phone

<div align="center">
  <img width="35%" alt="Home, a game's page, a system and Play next on Android" src="docs/screenshots/v005/gifs/phone-tour.gif" />
  &nbsp;&nbsp;
  <img width="35%" alt="Swiping through games in Cull on Android" src="docs/screenshots/v005/gifs/phone-cull.gif" />
</div>

## 💻 Platform Support

| Platform | Status            | Notes                                                                                        |
| -------- | ----------------- | -------------------------------------------------------------------------------------------- |
| Windows  | ✅Fully Supported | Windows 10/11                                                                                |
| Linux    | ⚠️ Untested       | AppImage & Flatpak                                                                           |
| Android  | ️✅Fully Supported | Everything should work. The most common emulators are supported, report any issues.          |
| macOS    | ⚠️ Untested       | Builds in CI but not verified on a device. I have no Apple hardware. Contributions welcome.  |
| iOS      | ⚠️ Untested       | No download yet. Builds in CI only, I have no Apple hardware. Contributions welcome.         |

---

## 🔒 Privacy

RARM is **local-first**. Your ROM library, scan results, playlists,
and RA credentials all stay on your device.

- Only the **MD5 hash** of a ROM is sent to RetroAchievements to look up its game
  ID; the ROM file itself never leaves your machine.
- Your username and API key are used solely to fetch your own progress from the RA API.
- When it starts, RARM asks GitHub for the latest release number, to tell you about
  updates. Nothing about you or your library is sent.

---

## 🤝 Contributing

Contributions are welcome!

1. **Report bugs**: open an issue with clear reproduction steps
2. **Suggest features**: open an [issue](https://github.com/GeorgeEnglezos/retroachievements-rom-manager/issues) with your idea
3. **Improve docs**: help make things clearer
4. **Share**: tell other RetroAchievements players about the project

---

## 📞 Support

- **Issues**: [GitHub Issues](https://github.com/GeorgeEnglezos/retroachievements-rom-manager/issues)
- **RetroAchievements**: [retroachievements.org](https://retroachievements.org/)

---

## 📜 License

Released under the [MIT License](LICENSE).

This project bundles third-party libraries inside `packages/raw_hash/src/vendor/`,
each of which stays under its own permissive license: rcheevos (MIT),
libchdr (BSD-3-Clause), and libchdr's bundled codecs zstd, miniz, lzma, and
dr_flac.

### Credits

The on-device GameCube/Wii disc hashing (CISO/WBFS/GCZ/RVZ readers in
`lib/services/` and `packages/raw_hash/`) is a Dart reimplementation of disc
formats and Wii cryptography documented by the
[Dolphin Emulator](https://dolphin-emu.org) project, in particular its `WiaAndRvz.md` format
spec and `LaggedFibonacciGenerator` (both CC0) and the Wii disc structure
described on [WiiBrew](https://wiibrew.org). Reconstructed byte-for-byte from
those references; no Dolphin GPL code is bundled. Thanks to both projects.

RetroAchievements is a trademark of its respective owners; this is an unofficial
community tool and is not affiliated with RetroAchievements.

---

[⬆ Back to Top](#retroachievements-rom-manager-rarm)
