import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/scraped_game.dart';
import '../console_map.dart';
import 'frontend.dart';
import 'host_folders.dart';
import 'media_files.dart';
import 'rom_index.dart';

/// RetroArch's thumbnails: `thumbnails/<system>/Named_Boxarts/<name>.png`,
/// named after the ROM file or the game's title in a playlist. It keeps no
/// other details.
class RetroArch extends Frontend {
  const RetroArch();

  static const _pictures = {
    'Named_Boxarts': 'boxart',
    'Named_Snaps': 'screenshot',
    'Named_Titles': 'title',
    'Named_Logos': 'marquee',
  };

  @override
  String get id => 'retroarch';

  @override
  String get name => 'RetroArch';

  @override
  List<String> usualFolders(HostFolders host, String romRoot) => [
        ...host.programs,
        if (host.roaming case final roaming?) ...[
          p.join(roaming, 'RetroArch'),
          p.join(roaming, 'EmuDeck', 'Emulators', 'RetroArch'),
        ],
        if (host.home case final home?) ...[
          p.join(home, '.config', 'retroarch'),
          p.join(home, '.var', 'app', 'org.libretro.RetroArch', 'config',
              'retroarch'),
          p.join(home, 'Library', 'Application Support', 'RetroArch'),
        ],
        for (final drive in host.drives) ...[
          p.join(drive, 'RetroArch'),
          p.join(drive, 'RetroArch-Win64'),
        ],
      ];

  @override
  bool isAt(String folder) => foldersIn(_folder(folder, 'thumbnails'))
      .any((s) => _pictures.keys
          .any((type) => Directory(p.join(s, type)).existsSync()));

  @override
  List<ScrapedGame> read(
      String folder, RomIndex roms, void Function(String) report) {
    final labels = _playlistLabels(_folder(folder, 'playlist'), roms, report);
    final images = <String, Map<String, String>>{};
    for (final system in foldersIn(_folder(folder, 'thumbnails'))) {
      final console = ConsoleMap.idForFolder(p.basename(system));
      if (console == null) continue;
      final systemRoms =
          roms.all.where((r) => roms.consoleOf(r) == console).toList();
      if (systemRoms.isEmpty) continue;
      for (final MapEntry(key: type, value: ours) in _pictures.entries) {
        final pictures = picturesIn(p.join(system, type));
        if (pictures.isEmpty) continue;
        for (final rom in systemRoms) {
          final label = labels[rom.path];
          final path = [
            ...rom.names,
            if (label != null) ...[label, label.split(' (').first],
          ].map((n) => pictures[mediaKey(_fileName(n))]).nonNulls.firstOrNull;
          if (path != null) (images[rom.path] ??= {}).putIfAbsent(ours, () => path);
        }
      }
    }
    return [
      for (final e in images.entries)
        ScrapedGame.untitled(e.key, images: e.value),
    ];
  }

  // RetroArch swaps each of these for an underscore, one for one.
  static String _fileName(String name) =>
      name.replaceAll(RegExp(r'[&*/:`"<>?\\|]'), '_');

  /// ROM path -> the title RetroArch shows for it.
  static Map<String, String> _playlistLabels(
      String folder, RomIndex roms, void Function(String) report) {
    final labels = <String, String>{};
    for (final file in filesUnder(folder)) {
      if (p.extension(file).toLowerCase() != '.lpl') continue;
      try {
        final items = (jsonDecode(File(file).readAsStringSync())
            as Map<String, dynamic>)['items'] as List;
        for (final item in items.cast<Map<String, dynamic>>()) {
          final label = item['label'] as String?;
          // A game inside an archive is written "archive.zip#game.ext".
          final path = (item['path'] as String?)?.split('#').first;
          if (label == null || label.isEmpty || path == null) continue;
          final rom = roms.at(resolvePath(folder, path));
          if (rom != null) labels[rom.path] = label;
        }
      } catch (e) {
        report('$file: $e'); // includes the plain-text lists of before 2019
      }
    }
    return labels;
  }

  /// The [kind] ('thumbnails' or 'playlist') folder: the one set in
  /// retroarch.cfg, else the usual one beside it.
  static String _folder(String folder, String kind) {
    try {
      final set = RegExp('^\\s*${kind}_directory\\s*=\\s*"([^"]+)"', multiLine: true)
          .firstMatch(File(p.join(folder, 'retroarch.cfg')).readAsStringSync())?[1];
      if (set != null && set != 'default') {
        // ":\" stands for RetroArch's own folder.
        return resolvePath(folder, set.replaceFirst(RegExp(r'^:[\\/]?'), ''));
      }
    } on FileSystemException {
      // No settings file, as on Android: the usual folder it is.
    }
    return p.join(folder, kind == 'playlist' ? 'playlists' : kind);
  }
}
