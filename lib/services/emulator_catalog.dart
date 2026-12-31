import 'package:path/path.dart' as p;

/// A known emulator type with launch defaults sourced from Playnite's emulator
/// database (source/Playnite/Emulation/Emulators/*/emulator.yaml).
class EmulatorKind {
  final String id;
  final String name;
  final RegExp exePattern; // matched against the file name, extension removed
  final String? standaloneArgs; // null for RetroArch (core-based, per system)
  final String? fullscreenFlag; // CLI flag for fullscreen, or null if none
  final String? windowedFlag; // for a kind that is fullscreen unless told not to

  const EmulatorKind(this.id, this.name, this.exePattern, this.standaloneArgs,
      this.fullscreenFlag, {this.windowedFlag});
}

/// Pure catalog: which emulator/core each console defaults to, and how to build
/// its launch arguments. No persistence; see [EmulatorStore].
class EmulatorCatalog {
  EmulatorCatalog._();

  static const customKindId = 'custom';

  /// Known emulator kinds. Order matters: first matching [exePattern] wins.
  static final List<EmulatorKind> kinds = [
    EmulatorKind('retroarch', 'RetroArch',
        RegExp(r'retroarch', caseSensitive: false), null, '-f'),
    // Anchored (unlike the others) because "dolphin" is a common word; covers
    // Dolphin.exe, DolphinQt.exe and Dolphin_Emulator-*.AppImage. No CLI
    // fullscreen flag.
    EmulatorKind('dolphin', 'Dolphin',
        RegExp(r'^dolphin((qt)?$|[-_ ]emu)', caseSensitive: false),
        '--exec="{file.path}" --batch', null),
    EmulatorKind('pcsx2', 'PCSX2',
        RegExp(r'pcsx2', caseSensitive: false),
        '-slowboot -- "{file.path}"', '-fullscreen'),
    EmulatorKind('duckstation', 'DuckStation',
        RegExp(r'duckstation', caseSensitive: false),
        '-batch "{file.path}"', '-fullscreen'),
    EmulatorKind('ppsspp', 'PPSSPP',
        RegExp(r'ppsspp', caseSensitive: false),
        '"{file.path}" --pause-menu-exit', '--fullscreen'),
    // Standalone emulators for systems RetroArch doesn't cover. Args from
    // Playnite's emulator database (or the emulator's own docs for the newer
    // forks). Exe patterns anchored, since these names are short and generic;
    // AppImage names go on with a version ("Cemu-2.6-x86_64").
    // Beta: not all launch end to end yet — the connection args are editable.
    EmulatorKind('azahar', 'Azahar', // 3DS (Citra fork)
        RegExp(r'^azahar([-_. ]|$)', caseSensitive: false), '"{file.path}"', '-f'),
    EmulatorKind('melonds', 'melonDS', // DS / DSi
        RegExp(r'^melonds([-_. ]|$)', caseSensitive: false), '"{file.path}"', '-f'),
    EmulatorKind('cemu', 'Cemu', // Wii U
        RegExp(r'^cemu([-_. ]|$)', caseSensitive: false),
        '-g "{file.path}"', '-f'),
    EmulatorKind('ryujinx', 'Ryujinx', // Switch
        RegExp(r'^ryujinx([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', '--fullscreen'),
    // yuzu forks: args read off their own shortcut builder (`-g "<path>"`,
    // `-f` for fullscreen), not the bare positional path.
    EmulatorKind('citron', 'Citron', // Switch (yuzu fork)
        RegExp(r'^citron([-_. ]|$)', caseSensitive: false), '-g "{file.path}"', '-f'),
    EmulatorKind('eden', 'Eden', // Switch (yuzu fork)
        RegExp(r'^eden([-_. ]|$)', caseSensitive: false), '-g "{file.path}"', '-f'),
    EmulatorKind('rpcs3', 'RPCS3', // PS3
        RegExp(r'^rpcs3', caseSensitive: false), '"{file.path}"', null),
    EmulatorKind('shadps4', 'shadPS4', // PS4
        RegExp(r'^shadps4', caseSensitive: false),
        '"{file.path}"', null),
    EmulatorKind('vita3k', 'Vita3K', // PS Vita
        RegExp(r'^vita3k', caseSensitive: false), '"{file.path}"', null),
    EmulatorKind('xemu', 'xemu', // Original Xbox
        RegExp(r'^xemu([-_. ]|$)', caseSensitive: false),
        '-dvd_path "{file.path}"', '-full-screen'),
    EmulatorKind('xenia', 'Xenia', // Xbox 360
        RegExp(r'^xenia', caseSensitive: false), '"{file.path}"', null),
    EmulatorKind('eglantine', 'Eglantine', // Switch 2 (Eden fork)
        RegExp(r'^eglantine([-_. ]|$)', caseSensitive: false),
        '-g "{file.path}"', '-f'),
    EmulatorKind('lichii', 'Lichii', // Switch 2 (Eglantine fork)
        RegExp(r'^lichii([-_. ]|$)', caseSensitive: false),
        '-g "{file.path}"', '-f'),
    EmulatorKind('sharpemu', 'SharpEmu', // PS5
        RegExp(r'^sharpemu([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', '--window-mode=borderless'),
    // PS5. Takes the game's folder; its launcher (kyty_launcher) can't be told
    // what to start.
    EmulatorKind('kytyps5', 'KytyPS5',
        RegExp(r'^kyty_emulator([-_. ]|$)', caseSensitive: false),
        '--game "{file.dir}"', '--fullscreen'),
    EmulatorKind('mgba', 'mGBA', // Game Boy, Color, Advance
        RegExp(r'^mgba([-_. ]|$)', caseSensitive: false), '"{file.path}"', '-f'),
    EmulatorKind('flycast', 'Flycast', // Dreamcast
        RegExp(r'^flycast([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', '-config window:fullscreen=yes'),
    // SNES; also RASnes9x, the build with achievements.
    EmulatorKind('snes9x', 'Snes9x',
        RegExp(r'^(ra)?snes9x', caseSensitive: false),
        '"{file.path}"', '-fullscreen'),
    EmulatorKind('bizhawk', 'BizHawk',
        RegExp(r'^emuhawk$', caseSensitive: false),
        '"{file.path}"', '--fullscreen'),
    // Started with a module per console, see [mednafenModule].
    EmulatorKind('mednafen', 'Mednafen',
        RegExp(r'^mednafen([-_. ]|$)', caseSensitive: false),
        null, '-video.fs 1'),
    // Whole name: the downloads are named mame0273b_64bit.exe and unpack it.
    EmulatorKind('mame', 'MAME',
        RegExp(r'^mame(64)?$', caseSensitive: false),
        '-rompath "{file.dir}" "{file.path}"', null, windowedFlag: '-window'),
    // Started with a libretro core and RetroAchievements' console id.
    EmulatorKind('ralibretro', 'RALibretro',
        RegExp(r'^ralibretro$', caseSensitive: false), null, null),
    // The builds RetroAchievements makes for its own achievements.
    EmulatorKind('ranes', 'RANes', // NES, Famicom Disk System
        RegExp(r'^ranes([-_. ]|$)', caseSensitive: false), '"{file.path}"', null),
    // Game Boy, Color, Advance. Its -f leaves the window small, and it remembers
    // its last mode, so both are set through its own setting.
    EmulatorKind('ravba', 'RAVBA',
        RegExp(r'^ra(vba|visualboyadvance)', caseSensitive: false),
        '"{file.path}"', 'geometry/fullScreen=1',
        windowedFlag: 'geometry/fullScreen=0'),
    EmulatorKind('raproject64', 'RAProject64', // N64
        RegExp(r'^rap(roject)?64$', caseSensitive: false), '"{file.path}"', null),
    EmulatorKind('rameka', 'RAMeka', // Master System, Game Gear and kin
        RegExp(r'^rameka', caseSensitive: false), '"{file.path}"', null),
    EmulatorKind('rapplewin', 'RAppleWin', // Apple II
        RegExp(r'^rapplewin$', caseSensitive: false), '-d1 "{file.path}"', '-f'),
    EmulatorKind('raquasi88', 'RAQUASI88', // PC-8000 / 8800
        RegExp(r'^raquasi88$', caseSensitive: false),
        '"{file.path}"', '-fullscreen', windowedFlag: '-window'),
    // Arcadia 2001, Interton VC 4000, Elektor. Remembers its last screen mode.
    EmulatorKind('winarcadia', 'WinArcadia',
        RegExp(r'^winarcadia([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', 'FULLSCREEN=ON', windowedFlag: 'FULLSCREEN=OFF'),
    // Game Boy, Color, Advance, DS. The flag has to come first and has no dash.
    EmulatorKind('skyemu', 'SkyEmu',
        RegExp(r'^skyemu([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', 'fullscreen'),
    // Emulators without achievements.
    EmulatorKind('mesen', 'Mesen',
        RegExp(r'^mesen([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', '--fullscreen'),
    // Started with a system name per console, see [aresSystem].
    EmulatorKind('ares', 'ares',
        RegExp(r'^ares([-_. ]|$)', caseSensitive: false), null, '--fullscreen'),
    EmulatorKind('project64', 'Project64', // N64
        RegExp(r'^project64$', caseSensitive: false), '"{file.path}"', null),
    EmulatorKind('vbam', 'VBA-M', // Same program as RAVBA
        RegExp(r'^visualboyadvance-m', caseSensitive: false),
        '"{file.path}"', 'geometry/fullScreen=1',
        windowedFlag: 'geometry/fullScreen=0'),
    EmulatorKind('sameboy', 'SameBoy', // Game Boy, Color
        RegExp(r'^sameboy$', caseSensitive: false), '"{file.path}"', '-f'),
    EmulatorKind('desmume', 'DeSmuME', // DS
        RegExp(r'^desmume', caseSensitive: false),
        '"{file.path}"', '--windowed-fullscreen'),
    EmulatorKind('stella', 'Stella', // Atari 2600
        RegExp(r'^stella([-_. ]|$)', caseSensitive: false),
        '"{file.path}"', '-fullscreen 1'),
    EmulatorKind('openmsx', 'openMSX',
        RegExp(r'^openmsx$', caseSensitive: false),
        '"{file.path}"', '-command "set fullscreen on"'),
    EmulatorKind('play', 'Play!', // PS2
        RegExp(r'^play!?$', caseSensitive: false),
        '--disc "{file.path}"', '--fullscreen'),
    // Android apps, found by package. There is no program to match on a PC.
    EmulatorKind('pizzaboyc', 'Pizza Boy C', _androidOnly, '"{file.path}"', null),
    EmulatorKind('pizzaboya', 'Pizza Boy A', _androidOnly, '"{file.path}"', null),
    EmulatorKind('pizzaboysc', 'Pizza Boy SC', _androidOnly, '"{file.path}"', null),
    EmulatorKind('yabasanshiro', 'Yaba Sanshiro', _androidOnly, '"{file.path}"', null),
    EmulatorKind('linkboy', 'Linkboy', _androidOnly, '"{file.path}"', null),
    EmulatorKind('droidarcadia', 'DroidArcadia', _androidOnly, '"{file.path}"', null),
  ];

  static final _androidOnly = RegExp(r'(?!)'); // matches nothing

  /// Console id -> the name ares has for it.
  static const Map<int, String> aresSystem = {
    1: 'Mega Drive', 2: 'Nintendo 64', 3: 'Super Famicom', 4: 'Game Boy',
    5: 'Game Boy Advance', 6: 'Game Boy Color', 7: 'Famicom', 8: 'PC Engine',
    9: 'Mega CD', 10: 'Mega 32X', 11: 'Master System', 12: 'PlayStation',
    14: 'Neo Geo Pocket Color', 15: 'Game Gear', 25: 'Atari 2600', 29: 'MSX2',
    33: 'SG-1000', 44: 'ColecoVision', 53: 'WonderSwan Color',
    76: 'PC Engine CD', 81: 'Famicom Disk System',
  };

  /// Console id -> the Mednafen module that runs it.
  static const Map<int, String> mednafenModule = {
    1: 'md', 3: 'snes', 4: 'gb', 5: 'gba', 6: 'gb', 7: 'nes', 8: 'pce',
    11: 'sms', 12: 'psx', 13: 'lynx', 14: 'ngp', 15: 'gg', 28: 'vb',
    38: 'apple2', 39: 'ss', 49: 'pcfx', 53: 'wswan', 76: 'pce', 81: 'nes',
  };

  /// RA console id -> default emulator kind id.
  static const Map<int, String> defaultKind = {
    1: 'retroarch', 2: 'retroarch', 3: 'retroarch', 4: 'retroarch',
    5: 'retroarch', 6: 'retroarch', 7: 'retroarch', 8: 'retroarch',
    9: 'retroarch', 10: 'retroarch', 11: 'retroarch', 12: 'retroarch',
    13: 'retroarch', 14: 'retroarch', 15: 'retroarch', 16: 'dolphin',
    17: 'retroarch', 18: 'retroarch', 21: 'pcsx2', 24: 'retroarch',
    25: 'retroarch', 27: 'retroarch', 28: 'retroarch', 39: 'retroarch',
    40: 'retroarch', 41: 'ppsspp', 43: 'retroarch', 19: 'dolphin',
    51: 'retroarch', 53: 'retroarch', 76: 'retroarch',
    23: 'retroarch', 29: 'retroarch', 33: 'retroarch', 37: 'retroarch',
    38: 'retroarch', 44: 'retroarch', 45: 'retroarch', 46: 'retroarch',
    47: 'retroarch', 49: 'retroarch', 56: 'retroarch', 57: 'retroarch',
    63: 'retroarch', 69: 'retroarch', 71: 'retroarch', 72: 'retroarch',
    73: 'retroarch', 74: 'retroarch', 75: 'retroarch', 80: 'retroarch',
    81: 'retroarch',
    77: 'bizhawk', // the libretro core has no Jaguar CD, by RA's own list
    // Standalone-only systems. 62 (3DS) has no libretro core; the negative ids
    // are the non-RA display consoles (see ConsoleMap.displayNames). DS (18)
    // stays on RetroArch's melonDS core; standalone melonDS defaults DSi (78).
    62: 'azahar', 78: 'melonds',
    -2: 'cemu', -1: 'ryujinx', -3: 'rpcs3', -4: 'shadps4',
    -5: 'vita3k', -6: 'xemu', -7: 'xenia', -8: 'eglantine', -9: 'sharpemu',
  };

  /// RA console id -> RetroArch core base name (gets `_libretro.dll`).
  static const Map<int, String> retroArchCore = {
    1: 'genesis_plus_gx', 2: 'mupen64plus_next', 3: 'snes9x', 4: 'gambatte',
    5: 'mgba', 6: 'gambatte', 7: 'fceumm', 8: 'mednafen_pce',
    9: 'genesis_plus_gx', 10: 'picodrive', 11: 'genesis_plus_gx',
    12: 'swanstation', 13: 'handy', 14: 'mednafen_ngp', 15: 'genesis_plus_gx',
    17: 'virtualjaguar', 18: 'melonds', 24: 'pokemini', 25: 'stella',
    27: 'fbneo', 28: 'mednafen_vb', 39: 'mednafen_saturn', 40: 'flycast',
    43: 'opera', 51: 'prosystem', 53: 'mednafen_wswan', 76: 'mednafen_pce',
    23: 'o2em', 29: 'bluemsx', 33: 'genesis_plus_gx', 37: 'cap32',
    38: 'applewin', 44: 'gearcoleco', 45: 'freeintv', 46: 'vecx',
    47: 'quasi88', 49: 'mednafen_pcfx', 56: 'neocd', 57: 'freechaf',
    63: 'potator', 69: 'sameduck', 71: 'ardens', 72: 'wasm4',
    73: 'amiarcadia', 74: 'amiarcadia', 75: 'amiarcadia', 80: 'uzem',
    81: 'fceumm',
  };

  /// Android's default core where its build is not named like [retroArchCore].
  static const _androidCore = {2: 'mupen64plus_next_gles3'};

  static const _gameBoyCores = ['sameboy', 'gearboy', 'mgba'];
  static const _pcEngineCores = ['mednafen_pce_fast', 'geargrafx'];

  /// RA console id -> the other cores RetroArch offers for it on Android.
  static const Map<int, List<String>> _otherAndroidCores = {
    1: ['picodrive', 'genesis_plus_gx_wide', 'blastem'],
    2: ['mupen64plus_next_gles2', 'parallel_n64'],
    3: [
      'snes9x2010', 'snes9x2005', 'snes9x2002', 'bsnes',
      'bsnes2014_accuracy', 'bsnes2014_balanced', 'bsnes2014_performance', //
    ],
    4: _gameBoyCores, 6: _gameBoyCores,
    5: ['gpsp', 'vbam', 'vba_next', 'mednafen_gba'],
    7: ['mesen', 'nestopia', 'quicknes'],
    8: _pcEngineCores, 76: _pcEngineCores,
    9: ['picodrive'],
    11: ['picodrive', 'gearsystem', 'smsplus'],
    12: ['pcsx_rearmed', 'mednafen_psx_hw', 'mednafen_psx'],
    13: ['mednafen_lynx', 'gearlynx'],
    14: ['race'],
    15: ['gearsystem', 'smsplus'],
    18: ['melondsds', 'desmume'],
    25: ['stella2014'],
    27: [
      'mame2003_plus', 'mame2003', 'mame2010', 'mame2016', 'mame', //
    ],
    29: ['fmsx'],
    33: ['gearsystem', 'bluemsx'],
    39: ['yabasanshiro', 'yabause'],
    44: ['bluemsx', 'jollycv'],
    81: ['mesen', 'nestopia'],
  };

  /// RetroArch cores that run [consoleId] on Android, RARM's default first.
  /// Empty when RetroArch has none.
  static List<String> androidCoresFor(int consoleId) {
    final core = _androidCore[consoleId] ?? retroArchCore[consoleId];
    return [?core, ...?_otherAndroidCores[consoleId]];
  }

  /// [core] as RetroArch's own core list spells it.
  static String coreName(String core) => _coreNames[core] ?? core;

  static const _coreNames = {
    'amiarcadia': 'AmiArcadia', 'applewin': 'AppleWin', 'ardens': 'Ardens',
    'blastem': 'BlastEm', 'bluemsx': 'blueMSX', 'bsnes': 'bsnes',
    'bsnes2014_accuracy': 'bsnes 2014 Accuracy',
    'bsnes2014_balanced': 'bsnes 2014 Balanced',
    'bsnes2014_performance': 'bsnes 2014 Performance',
    'cap32': 'Caprice32', 'desmume': 'DeSmuME', 'fbneo': 'FinalBurn Neo',
    'fceumm': 'FCEUmm', 'flycast': 'Flycast', 'fmsx': 'fMSX',
    'freechaf': 'FreeChaF', 'freeintv': 'FreeIntv', 'gambatte': 'Gambatte',
    'gearboy': 'Gearboy', 'gearcoleco': 'Gearcoleco',
    'geargrafx': 'Geargrafx', 'gearlynx': 'Gearlynx',
    'gearsystem': 'Gearsystem', 'genesis_plus_gx': 'Genesis Plus GX',
    'genesis_plus_gx_wide': 'Genesis Plus GX Wide', 'gpsp': 'gpSP',
    'handy': 'Handy', 'jollycv': 'JollyCV', 'mame': 'MAME',
    'mame2003': 'MAME 2003', 'mame2003_plus': 'MAME 2003-Plus',
    'mame2010': 'MAME 2010', 'mame2016': 'MAME 2016',
    'mednafen_gba': 'Beetle GBA', 'mednafen_lynx': 'Beetle Lynx',
    'mednafen_ngp': 'Beetle NeoPop', 'mednafen_pce': 'Beetle PCE',
    'mednafen_pce_fast': 'Beetle PCE Fast', 'mednafen_pcfx': 'Beetle PC-FX',
    'mednafen_psx': 'Beetle PSX', 'mednafen_psx_hw': 'Beetle PSX HW',
    'mednafen_saturn': 'Beetle Saturn', 'mednafen_vb': 'Beetle VB',
    'mednafen_wswan': 'Beetle Cygne', 'melonds': 'melonDS',
    'melondsds': 'melonDS DS', 'mesen': 'Mesen', 'mgba': 'mGBA',
    'mupen64plus_next_gles2': 'Mupen64Plus-Next GLES2',
    'mupen64plus_next_gles3': 'Mupen64Plus-Next GLES3', 'neocd': 'NeoCD',
    'nestopia': 'Nestopia', 'o2em': 'O2EM', 'opera': 'Opera',
    'parallel_n64': 'ParaLLEl N64', 'pcsx_rearmed': 'PCSX ReARMed',
    'picodrive': 'PicoDrive', 'pokemini': 'PokeMini', 'potator': 'Potator',
    'prosystem': 'ProSystem', 'quasi88': 'QUASI88', 'quicknes': 'QuickNES',
    'race': 'RACE', 'sameboy': 'SameBoy', 'sameduck': 'SameDuck',
    'smsplus': 'SMS Plus GX', 'snes9x': 'Snes9x', 'snes9x2002': 'Snes9x 2002',
    'snes9x2005': 'Snes9x 2005', 'snes9x2010': 'Snes9x 2010',
    'stella': 'Stella', 'stella2014': 'Stella 2014',
    'swanstation': 'SwanStation', 'uzem': 'Uzem', 'vba_next': 'VBA Next',
    'vbam': 'VBA-M', 'vecx': 'vecx', 'virtualjaguar': 'Virtual Jaguar',
    'wasm4': 'WASM-4', 'yabasanshiro': 'YabaSanshiro', 'yabause': 'Yabause',
  };

  /// The CLI flag that makes the [kindId] at [exePath] start fullscreen, or in
  /// a window when not [fullscreen]. Null when it has none (Dolphin, custom).
  static String? screenFlag(String kindId, String exePath,
      {required bool fullscreen}) {
    // Only the Windows build of Snes9x has one.
    if (kindId == 'snes9x' && !exePath.toLowerCase().endsWith('.exe')) {
      return null;
    }
    final kind = kindById(kindId);
    return fullscreen ? kind?.fullscreenFlag : kind?.windowedFlag;
  }

  static EmulatorKind? kindById(String id) {
    for (final k in kinds) {
      if (k.id == id) return k;
    }
    return null;
  }

  /// Android package name -> catalog kind id. Used so a picked emulator app maps
  /// to the same kind as its desktop build (for naming/consistency); launching
  /// on Android is generic (intent), so this doesn't affect args.
  static const Map<String, String> androidPackageKind = {
    'com.retroarch': 'retroarch',
    'com.retroarch.aarch64': 'retroarch',
    'org.ppsspp.ppsspp': 'ppsspp',
    'org.ppsspp.ppssppgold': 'ppsspp',
    'com.github.stenzek.duckstation': 'duckstation',
    'org.dolphinemu.dolphinemu': 'dolphin',
    // PS2: AetherSX2 + the NetherSX2 turnip/classic forks + ArmSX2/ArmSX3.
    'xyz.aethersx2.android': 'pcsx2',
    'xyz.aethersx2.tturnip': 'pcsx2',
    'xyz.aethersx2.cturnip': 'pcsx2',
    'com.armsx2': 'pcsx2',
    'com.armsx3': 'pcsx2',
    'com.nanodata.armsx2': 'pcsx2',
    // Dreamcast: standalone Flycast. Console 40 still defaults to RetroArch
    // (which runs the same core), so this one is connected by hand.
    'com.flycast.emulator': 'flycast',
    // Nintendo DS: melonDS official, .dev and the melonDualDS dual-screen fork.
    'me.magnum.melonds': 'melonds',
    'me.magnum.melonds.dev': 'melonds',
    'me.magnum.melondualds': 'melonds',
    // 3DS: Lime3DS, and by pattern the rest of the Citra family (Citra MMJ,
    // Azahar). They all ship org.citra.citra_emu.* classes.
    'io.github.lime3ds.android': 'azahar',
    'com.sky.SkyEmu': 'skyemu',
    'com.pixelrespawn.linkboy': 'linkboy',
    'com.amigan.droidarcadia': 'droidarcadia',
  };

  /// Substring fallbacks, checked after [androidPackageKind]. Emulators fork
  /// faster than a package list can be maintained (ArmSX3, melonDS .dev,
  /// Lime3DS, Azahar, the MMJ builds), and every fork keeps the original name
  /// in its id. Keep each pattern specific enough not to catch ordinary apps:
  /// `dolphinemu`, not `dolphin`, or Dolphin Browser matches; `org.citra`, not
  /// `citra`, which is a common word in other app ids.
  static const _packagePatterns = {
    'retroarch': 'retroarch',
    'ppsspp': 'ppsspp',
    'duckstation': 'duckstation',
    'dolphinemu': 'dolphin',
    'aethersx2': 'pcsx2',
    'armsx': 'pcsx2',
    'pcsx2': 'pcsx2',
    'melonds': 'melonds',
    'melondual': 'melonds',
    'org.citra': 'azahar',
    'citra_emu': 'azahar',
    'lime3ds': 'azahar',
    'azahar': 'azahar',
    'flycast': 'flycast',
    // Pizza Boy has a free and a paid app per console family. The Game Boy one
    // is plain 'pizzaboy', so it comes last.
    'dbtecno.pizzaboygba': 'pizzaboya',
    'dbtecno.pizzaboysc': 'pizzaboysc',
    'dbtecno.pizzaboy': 'pizzaboyc',
    'yabasanshiro': 'yabasanshiro',
    'yabasanshioro': 'yabasanshiro', // how version 2 spells it
  };

  /// Emulator kind id for an Android [package]; [customKindId] if unknown.
  static String detectKindFromPackage(String package) {
    final exact = androidPackageKind[package];
    if (exact != null) return exact;
    final lower = package.toLowerCase();
    for (final entry in _packagePatterns.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }
    return customKindId;
  }

  /// Linux programs without an extension, lower case, matched whole: Flathub
  /// app ids (Flatpak names its launch scripts after them) and the names
  /// distributions install. Never by pattern: `dolphin` and `org.kde.dolphin`
  /// are KDE's file manager.
  static const _linuxPrograms = {
    'org.libretro.retroarch': 'retroarch',
    'org.dolphinemu.dolphin-emu': 'dolphin',
    'io.github.shiiion.primehack': 'dolphin',
    'net.pcsx2.pcsx2': 'pcsx2',
    'org.duckstation.duckstation': 'duckstation',
    'org.ppsspp.ppsspp': 'ppsspp',
    'org.azahar_emu.azahar': 'azahar',
    'net.kuribo64.melonds': 'melonds',
    'info.cemu.cemu': 'cemu',
    'app.ryujinx.ryujinx': 'ryujinx',
    'io.github.ryubing.ryujinx': 'ryujinx',
    'net.rpcs3.rpcs3': 'rpcs3',
    'net.shadps4.shadps4': 'shadps4',
    'app.xemu.xemu': 'xemu',
    'dev.eden_emu.eden': 'eden',
    'io.mgba.mgba': 'mgba',
    'org.flycast.flycast': 'flycast',
    'com.snes9x.snes9x': 'snes9x',
    'org.mamedev.mame': 'mame',
    'dev.ares.ares': 'ares',
    'com.vba_m.visualboyadvance-m': 'vbam',
    'io.github.sameboy.sameboy': 'sameboy',
    'org.desmume.desmume': 'desmume',
    'io.github.stella_emu.stella': 'stella',
    'org.openmsx.openmsx': 'openmsx',
    'org.purei.play': 'play', // not `play`, which is an audio player
    'retroarch': 'retroarch',
    'dolphin-emu': 'dolphin',
    'pcsx2': 'pcsx2',
    'pcsx2-qt': 'pcsx2',
    'duckstation': 'duckstation',
    'duckstation-qt': 'duckstation',
    'ppsspp': 'ppsspp',
    'ppssppsdl': 'ppsspp',
    'ppssppqt': 'ppsspp',
    'azahar': 'azahar',
    'melonds': 'melonds',
    'cemu': 'cemu',
    'ryujinx': 'ryujinx',
    'citron': 'citron',
    'eden': 'eden',
    'rpcs3': 'rpcs3',
    'shadps4': 'shadps4',
    'vita3k': 'vita3k',
    'xemu': 'xemu',
    'eglantine': 'eglantine',
    'lichii': 'lichii',
    'sharpemu': 'sharpemu',
    'kyty_emulator': 'kytyps5',
    'mgba': 'mgba',
    'mgba-qt': 'mgba',
    'flycast': 'flycast',
    'snes9x-gtk': 'snes9x',
    'mednafen': 'mednafen',
    'mame': 'mame',
    'mesen': 'mesen',
    'ares': 'ares',
    'visualboyadvance-m': 'vbam',
    'sameboy': 'sameboy',
    'desmume': 'desmume',
    'stella': 'stella',
    'openmsx': 'openmsx',
  };

  /// Words in the names of helpers that sit beside an emulator or install it:
  /// eden-cli.exe, azahar-room.exe, pcsx2-v2-windows-x64-installer.exe.
  static const _helperWords = {
    'cmd', 'cli', 'room', 'headless', 'tool', 'installer', 'setup',
    'uninstall', 'updater', 'crash', 'dump',
  };

  static final _programExtension =
      RegExp(r'\.(exe|appimage|app)$', caseSensitive: false);
  static final _wordBreak = RegExp(r'[-_. ]+');

  /// Best-effort emulator kind id from an exe path; [customKindId] if none match.
  static String detectKind(String exePath) {
    // Parse with the windows context so backslash paths are split correctly
    // even on a non-Windows host (e.g. CI); it takes forward slashes too.
    final name = p.windows.basename(exePath);
    final stem = name.replaceFirst(_programExtension, '');
    final lower = stem.toLowerCase();
    if (stem == name) return _linuxPrograms[lower] ?? customKindId;
    if (lower.split(_wordBreak).any(_helperWords.contains)) return customKindId;
    for (final k in kinds) {
      if (k.exePattern.hasMatch(stem)) return k.id;
    }
    return customKindId;
  }

  /// Default launch args (program excluded, with {file.path}) for [consoleId]
  /// under an emulator of [kindId] at [exePath], or null when there's no
  /// sensible default (e.g. RetroArch with no known core for the console).
  static String? defaultArgsFor(int consoleId, String kindId, String exePath) {
    if (kindId == 'retroarch') {
      final core = retroArchCore[consoleId];
      if (core == null) return null;
      // Elsewhere the cores folder depends on how RetroArch was installed;
      // given a bare name it looks in the one it is set up with.
      if (!exePath.toLowerCase().endsWith('.exe')) {
        return '-L $core "{file.path}"';
      }
      // On Windows cores are `<exeDir>\cores\<core>_libretro.dll`. Use the
      // windows context so parsing works off-Windows (CI) too.
      final dll =
          p.windows.join(p.windows.dirname(exePath), 'cores', '${core}_libretro.dll');
      return '-L "$dll" "{file.path}"';
    }
    if (kindId == 'mednafen') {
      final module = mednafenModule[consoleId];
      return module == null ? null : '-force_module $module "{file.path}"';
    }
    if (kindId == 'ares') {
      final system = aresSystem[consoleId];
      return system == null ? null : '--system "$system" "{file.path}"';
    }
    if (kindId == 'ralibretro') {
      final core = retroArchCore[consoleId];
      return core == null
          ? null
          : '--core ${core}_libretro --system $consoleId --game "{file.path}"';
    }
    return kindById(kindId)?.standaloneArgs;
  }

  /// Kinds that can run consoles besides those they are the [defaultKind] of,
  /// the likeliest pick first.
  static final Map<String, Set<int>> _alsoRuns = {
    'citron': {-1},
    'eden': {-1},
    'lichii': {-8},
    'kytyps5': {-9},
    'melonds': {18},
    'duckstation': {12},
    'mgba': {4, 5, 6},
    'flycast': {40},
    'snes9x': {3},
    'mame': {27},
    'ralibretro': retroArchCore.keys.toSet(),
    'bizhawk': {
      1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 17, 18, 23, 25, 28,
      29, 39, 44, 45, 46, 49, 51, 53, 57, 76, 80, 81, //
    },
    'mednafen': mednafenModule.keys.toSet(),
    'ranes': {7, 81},
    'ravba': {4, 5, 6},
    'raproject64': {2},
    'rameka': {11, 15, 33, 44},
    'rapplewin': {38},
    'raquasi88': {47},
    'winarcadia': {73, 74, 75},
    'skyemu': {4, 5, 6, 18},
    'mesen': {3, 4, 5, 6, 7, 8, 11, 15, 53, 76, 81},
    'ares': aresSystem.keys.toSet(),
    'project64': {2},
    'vbam': {4, 5, 6},
    'sameboy': {4, 6},
    'desmume': {18},
    'stella': {25},
    'openmsx': {29},
    'play': {21},
    'pizzaboyc': {4, 6},
    'pizzaboya': {5},
    'pizzaboysc': {1, 9, 11, 15},
    'yabasanshiro': {39},
    'linkboy': {4, 5, 6},
    'droidarcadia': {73, 74, 75},
  };

  /// Every kind that can run [consoleId], the default first. Drives the
  /// "Play with…" picker; [defaultKind] still decides auto-connect.
  static List<String> kindsForConsole(int consoleId) => [
        if (defaultKind[consoleId] != null) defaultKind[consoleId]!,
        for (final e in _alsoRuns.entries)
          if (e.value.contains(consoleId)) e.key,
      ];

  /// Every console [kindId] can run (used for auto-connect).
  static List<int> consolesForKind(String kindId) => [
        for (final e in defaultKind.entries)
          if (e.value == kindId) e.key,
        ...?_alsoRuns[kindId],
      ];
}
