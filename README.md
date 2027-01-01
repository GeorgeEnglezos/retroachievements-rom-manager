<p align="center">
  <img src="design/app-icon/final/app-icon.svg" width="128" alt="RARM icon" />
</p>

<h1 align="center">Retroachievements Rom Manager (RARM)</h1>

<p align="center">
  <img src="https://img.shields.io/badge/platform-Windows%20%7C%20macOS%20%7C%20Linux%20%7C%20Android-blue" alt="Platform" />
  <a href="https://flutter.dev"><img src="https://img.shields.io/badge/built%20with-Flutter-02569B?logo=flutter" alt="Built with Flutter" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="License: MIT" /></a>
  <a href="https://github.com/GeorgeEnglezos/retroachievements-rom-manager/attestations"><img src="https://img.shields.io/badge/builds-signed%20by%20GitHub%20Actions-2ea44f?logo=githubactions&logoColor=white" alt="Builds signed by GitHub Actions" /></a>
</p>

A desktop and Android app that helps you manage and clean up your ROM library. It scans your local ROMs, identifies each game and matches it against [RetroAchievements](https://retroachievements.org/), so you can see which games have achievements, how popular they are and what you have already played.

<table>
  <tr>
    <td width="80%"><img width="100%" alt="Going through RARM: Home, the library, a system, a game's achievements, Play next, Cull and Storage" src="docs/media/intro.gif" /></td>
    <td width="20%"><img width="100%" alt="The same on an Android phone: Home, a game's page, the library, a system, Play next, Cull and Storage" src="docs/media/phone-intro.gif" /></td>
  </tr>
</table>

## What it does

- **Scans and identifies** your ROMs by their hash, then matches them against RetroAchievements.
- Shows **achievements and your progress** for every game: casual and hardcore, points and when you last played.
- **Cull** goes through your games one at a time, so you can keep, favorite or trash each one.
- **Filters** narrow a system by achievement status, progress, genre, region and more, and flag duplicates and misfiled ROMs.
- **Storage** shows which systems and games take the most space, and how much converting to CHD or RVZ would save.
- **Play next** ranks the games you own by how many people play them on RetroAchievements.
- Favorites, your own playlists, and launching games in your emulator.

### What is RetroAchievements?

[RetroAchievements](https://retroachievements.org/) adds achievements to retro games played through supported emulators. Each game is identified by the hash of its file, and the site tracks the achievements you've earned per game.

## Getting started

You need:

- A free [RetroAchievements account](https://retroachievements.org/) and your **web API key** (found at [retroachievements.org/settings?tab=applications](https://retroachievements.org/settings?tab=applications)).
- A local library of ROMs you legally own.

### Install

Download the file for your platform from the [latest release](https://github.com/GeorgeEnglezos/retroachievements-rom-manager/releases/latest):

| Platform | File |
|----------|------|
| Windows | `rarm-setup-vX.X.X.exe` (installer) or `rarm-windows-vX.X.X.zip` (portable) |
| macOS | `rarm-macos-vX.X.X.zip` |
| Linux | `rarm-vX.X.X-x86_64.AppImage` or `rarm-vX.X.X-x86_64.flatpak` |
| Android | `rarm-android-vX.X.X.apk` |

#### Opening it on a Mac

Apple hasn't checked (notarized) this app, so macOS blocks it the first time. To open it:

1. Unzip `rarm-macos-vX.X.X.zip`, open `rarm.dmg`, drag the app to **Applications** and open it. Close the warning that appears.
2. Open **System Settings > Privacy & Security** and scroll down to **Security**.
3. Press **Open Anyway** beside the message about rarm, then confirm.

You may have to do this again after an update. [Apple's guide](https://support.apple.com/en-us/102445) explains the warning.

### First run

A short setup wizard walks you through it:

1. **Accounts**: enter your RetroAchievements **username** and **Web API key**, then hit **Sign in** (**Get my API key** opens the right RA page). ScreenScraper is optional, for covers. You can also continue without an account: RARM still lists and starts your games, without achievements
2. **Library**: add the folder that holds your roms, or several on different drives; fix any console it guessed wrong, and untick any folder you don't want scanned and displayed in the app
3. **Emulators**: tick the ones RARM found, search a folder, or add one by hand
4. **Style**: pick a theme, the UI scale, and Cleaning or Kiosk mode
5. **Scan**: start the first scan (or choose **Later** and scan from the home screen). The app hashes each ROM and matches it against RetroAchievements

<div align="center">
  <img width="100%" alt="The setup wizard: account, ROM folder, style and first scan" src="docs/media/setup.gif" />
</div>

## Features

### Library

- **Search** every system at once, or open one system and sort it by name, achievements, progress or last played.
- Switch between a **list** and a **grid** of box art.
- **Filter** by status, progress, genre and tags such as region and language.
- Ctrl or Shift click to **select several games**, then add them to favorites or a playlist, or move them to the Recycle Bin.
- **Right-click** a game for its details, playlists, a desktop shortcut and more.

<table>
  <tr>
    <td width="80%"><img width="100%" alt="Browsing the library: searching every system, filtering, sorting by progress, list and grid views, selecting several games, the right-click menu and a playlist" src="docs/media/library.gif" /></td>
    <td width="20%"><img width="100%" alt="The library on an Android phone: a system, filtering by progress, list and grid views" src="docs/media/phone-library.gif" /></td>
  </tr>
</table>

### Game page

Every achievement as a badge or a list, with the ones you earned, the missable ones and the ones needed to beat the game marked. Beside them are your points, the box art, screenshots and release details.

<table>
  <tr>
    <td width="80%"><img width="100%" alt="A game's page: progress, achievement badges, the full set, the achievement list and the box art" src="docs/media/game.gif" /></td>
    <td width="20%"><img width="100%" alt="A game's page on an Android phone: progress, achievement badges and the achievement list" src="docs/media/phone-game.gif" /></td>
  </tr>
</table>

### Cull

Go through a system one game at a time, with the box art and RetroAchievements data on every card. Swipe, use the buttons or press the arrow keys. Trashed games go to the **Trash** playlist; RARM deletes nothing until you delete it there.

<table>
  <tr>
    <td width="80%"><img width="100%" alt="Deciding on games one by one in Cull: keep, trash, favorite, undo and opening a game's details" src="docs/media/cull.gif" /></td>
    <td width="20%"><img width="100%" alt="Cull on an Android phone: swiping to keep, favorite, undo and a game's details" src="docs/media/phone-cull.gif" /></td>
  </tr>
</table>

### Storage

See your disk usage by system, then by game, largest first. The **compression advisor** finds uncompressed disc images and estimates what converting them to CHD or RVZ would save.

<table>
  <tr>
    <td width="80%"><img width="100%" alt="Storage: systems by size, the games inside a system and the compression advisor" src="docs/media/storage.gif" /></td>
    <td width="20%"><img width="100%" alt="Storage on an Android phone: the compression advisor and the games inside a system" src="docs/media/phone-storage.gif" /></td>
  </tr>
</table>

### Settings

Pick one of **11 themes**, zoom the whole app, and choose what gets scanned. **Kiosk mode** hides the maintenance tabs, scans and delete buttons, so you can hand the app to someone else. A controller works in both modes.

<table>
  <tr>
    <td width="80%"><img width="100%" alt="Settings: switching between themes and turning on Kiosk mode" src="docs/media/settings.gif" /></td>
    <td width="20%"><img width="100%" alt="Settings on an Android phone, switching between themes" src="docs/media/phone-settings.gif" /></td>
  </tr>
</table>

## Platforms

| Platform | Status | Notes |
|----------|--------|-------|
| Windows | Supported | Windows 10 and 11 |
| Android | Supported | The most common emulators work; report any that don't |
| Linux | Untested | AppImage and Flatpak |
| macOS | Untested | The app is not notarized |
| iOS | No download yet | Untested |

I have no Apple hardware, and the Linux builds are untested too, so testers are welcome.

## Privacy

RARM is **local-first**. Your ROM library, scan results, playlists,
and RA credentials all stay on your device.

- Only the **MD5 hash** of a ROM is sent to RetroAchievements to look up its game
  ID; the ROM file itself never leaves your machine.
- Your username and API key are used solely to fetch your own progress from the RA API.
- If you download artwork, the titles of the games you download it for, taken from their
  file names, are sent to the site you picked for each kind of artwork:
  [TheGamesDB](https://thegamesdb.net) or, once you sign in,
  [ScreenScraper](https://www.screenscraper.fr). The other one is asked for what the first
  doesn't have, unless you turn that off. ScreenScraper also gets a ROM's MD5 hash, which
  finds hacks and renamed files. No title or hash is sent until you press Download or
  search for a cover; before that RARM only asks how many lookups are left.
- Your ScreenScraper username and password are kept on your device and sent only to
  ScreenScraper.
- When it starts, RARM asks GitHub for the latest release number, to tell you about
  updates. Nothing about you or your library is sent.

## Contributing and support

- **Report bugs or suggest features**: open an [issue](https://github.com/GeorgeEnglezos/retroachievements-rom-manager/issues). For bugs, include the steps to reproduce them.
- **Improve the docs**: help make things clearer.
- **Share it**: tell other RetroAchievements players about the project.

## Credits

Downloaded artwork and game details come from [ScreenScraper](https://www.screenscraper.fr)
and [TheGamesDB](https://thegamesdb.net), both run by their communities.

The on-device GameCube/Wii disc hashing (CISO/WBFS/GCZ/RVZ readers in
`lib/services/` and `packages/raw_hash/`) is a Dart reimplementation of disc
formats and Wii cryptography documented by the
[Dolphin Emulator](https://dolphin-emu.org) project, in particular its `WiaAndRvz.md` format
spec and `LaggedFibonacciGenerator` (both CC0) and the Wii disc structure
described on [WiiBrew](https://wiibrew.org). Reconstructed byte-for-byte from
those references; no Dolphin GPL code is bundled. Thanks to both projects.

## License

Released under the [MIT License](LICENSE).

This project bundles third-party libraries inside `packages/raw_hash/src/vendor/`,
each of which stays under its own permissive license: rcheevos (MIT),
libchdr (BSD-3-Clause), and libchdr's bundled codecs zstd, miniz, lzma, and
dr_flac.

RetroAchievements is a trademark of its respective owners; this is an unofficial
community tool and is not affiliated with RetroAchievements.
