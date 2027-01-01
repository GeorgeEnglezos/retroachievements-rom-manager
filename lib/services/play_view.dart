import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/folder_stats.dart' show formatBytes;
import '../models/rom_result.dart' show gameDisplayName;
import 'app_mode.dart';
import 'display_name.dart';
import 'rom_name.dart';
import 'rom_tap.dart';
import 'n3ds_files.dart';
import 'switch_grouping.dart';
import 'pref_keys.dart';

/// Whether folder listings are pinned to one layout, or keep following the
/// toolbar's list/grid toggle.
enum PlayLayout { follow, list, grid }

/// What one mode shows and does. Cleaning and Kiosk each keep their own;
/// [playView] is the one in force.
@immutable
class PlayView {
  /// The "N ACH" badge, the earned/total read and the progress bar.
  final bool achievementCount;

  /// The "HOT" badge.
  final bool hot;

  /// The "NO ACH" badge.
  final bool noAchievements;

  /// Filename-derived tag chips (region, HACK, ENG…).
  final bool fileTags;

  /// Every copy of a game in a folder, not just one.
  final bool duplicates;

  /// Full system names instead of folder names.
  final bool fullNames;

  /// Folders of the same console as one card in Library.
  final bool combineSystems;

  /// The folder name on a system's card, and sizes everywhere.
  final bool folderDetails;

  /// The Play next tab.
  final bool playNext;

  /// The Cull tab.
  final bool cull;

  /// The Storage tab.
  final bool storage;

  /// The Logs tab.
  final bool logs;

  /// Scanning, looking games up and the scan report.
  final bool scan;

  /// Selecting several games.
  final bool select;

  /// Deleting files and leaving them out of scans.
  final bool delete;

  final PlayLayout layout;

  /// What a click on a game does.
  final RomTapAction tap;

  /// The defaults are Kiosk's: a clean shelf of art, names and achievement
  /// counts, with nothing that could cost someone their ROMs.
  const PlayView({
    this.achievementCount = true,
    this.hot = true,
    this.noAchievements = false,
    this.fileTags = false,
    this.duplicates = false,
    this.fullNames = true,
    this.combineSystems = false,
    this.folderDetails = false,
    this.playNext = true,
    this.cull = false,
    this.storage = false,
    this.logs = false,
    this.scan = false,
    this.select = false,
    this.delete = false,
    this.layout = PlayLayout.follow,
    this.tap = RomTapAction.detail,
  });

  /// Cleaning's defaults: everything on. Spelled out in full so a later change
  /// to a Kiosk default can't quietly strip Cleaning too.
  static const all = PlayView(
    achievementCount: true,
    hot: true,
    noAchievements: true,
    fileTags: true,
    duplicates: true,
    fullNames: true,
    combineSystems: false,
    folderDetails: true,
    playNext: true,
    cull: true,
    storage: true,
    logs: true,
    scan: true,
    select: true,
    delete: true,
    layout: PlayLayout.follow,
    tap: RomTapAction.detail,
  );

  PlayView copyWith({
    bool? achievementCount,
    bool? hot,
    bool? noAchievements,
    bool? fileTags,
    bool? duplicates,
    bool? fullNames,
    bool? combineSystems,
    bool? folderDetails,
    bool? playNext,
    bool? cull,
    bool? storage,
    bool? logs,
    bool? scan,
    bool? select,
    bool? delete,
    PlayLayout? layout,
    RomTapAction? tap,
  }) =>
      PlayView(
        achievementCount: achievementCount ?? this.achievementCount,
        hot: hot ?? this.hot,
        noAchievements: noAchievements ?? this.noAchievements,
        fileTags: fileTags ?? this.fileTags,
        duplicates: duplicates ?? this.duplicates,
        fullNames: fullNames ?? this.fullNames,
        combineSystems: combineSystems ?? this.combineSystems,
        folderDetails: folderDetails ?? this.folderDetails,
        playNext: playNext ?? this.playNext,
        cull: cull ?? this.cull,
        storage: storage ?? this.storage,
        logs: logs ?? this.logs,
        scan: scan ?? this.scan,
        select: select ?? this.select,
        delete: delete ?? this.delete,
        layout: layout ?? this.layout,
        tap: tap ?? this.tap,
      );

  Map<String, dynamic> toJson() => {
        'achievementCount': achievementCount,
        'hot': hot,
        'noAchievements': noAchievements,
        'fileTags': fileTags,
        'duplicates': duplicates,
        'fullNames': fullNames,
        'combineSystems': combineSystems,
        'folderDetails': folderDetails,
        'playNext': playNext,
        'cull': cull,
        'storage': storage,
        'logs': logs,
        'scan': scan,
        'select': select,
        'delete': delete,
        'layout': layout.name,
        'tap': tap.name,
      };

  /// Missing keys fall back to [d], so a setting added after the user last
  /// saved reads as its default instead of as off.
  factory PlayView.fromJson(Map<String, dynamic> j,
          [PlayView d = const PlayView()]) =>
      PlayView(
        achievementCount: j['achievementCount'] as bool? ?? d.achievementCount,
        hot: j['hot'] as bool? ?? d.hot,
        noAchievements: j['noAchievements'] as bool? ?? d.noAchievements,
        fileTags: j['fileTags'] as bool? ?? d.fileTags,
        duplicates: j['duplicates'] as bool? ?? d.duplicates,
        fullNames: j['fullNames'] as bool? ?? d.fullNames,
        combineSystems: j['combineSystems'] as bool? ?? d.combineSystems,
        folderDetails: j['folderDetails'] as bool? ?? d.folderDetails,
        playNext: j['playNext'] as bool? ?? d.playNext,
        cull: j['cull'] as bool? ?? d.cull,
        storage: j['storage'] as bool? ?? d.storage,
        logs: j['logs'] as bool? ?? d.logs,
        scan: j['scan'] as bool? ?? d.scan,
        select: j['select'] as bool? ?? d.select,
        delete: j['delete'] as bool? ?? d.delete,
        layout: PlayLayout.values.asNameMap()[j['layout']] ?? d.layout,
        tap: RomTapAction.values.asNameMap()[j['tap']] ?? d.tap,
      );
}

/// Kiosk's choices, shared across screens. Settings writes them; [AppShell]
/// rebuilds from them, which re-runs every mounted screen's build.
final ValueNotifier<PlayView> playViewListenable =
    ValueNotifier(const PlayView());

/// Cleaning's choices, shared the same way.
final ValueNotifier<PlayView> cleaningViewListenable =
    ValueNotifier(PlayView.all);

ValueNotifier<PlayView> playViewOf(AppMode mode) =>
    mode == AppMode.cleaning ? cleaningViewListenable : playViewListenable;

/// The choices in force right now.
PlayView get playView => playViewOf(appModeListenable.value).value;

/// [bytes] as text, or null while sizes are hidden.
String? shownSize(int bytes) =>
    playView.folderDetails ? formatBytes(bytes) : null;

String _keyOf(AppMode mode) =>
    mode == AppMode.cleaning ? PrefKeys.cleaningView : PrefKeys.playView;

// Names, combined systems and the click have a live value of their own that
// many screens listen to; it follows the mode in force.
void _publish() {
  final v = playView;
  nameModeListenable.value =
      v.fullNames ? NameMode.systemName : NameMode.folderName;
  combineSystemsListenable.value = v.combineSystems;
  romTapListenable.value = v.tap;
}

/// Reads both modes' saved choices. Call once at startup, after the name,
/// combine and click settings: older versions shared those three between the
/// modes, so what they hold is each mode's starting value.
Future<void> initPlayView() async {
  final prefs = await SharedPreferences.getInstance();
  PlayView shared(PlayView d) => d.copyWith(
        fullNames: nameModeListenable.value == NameMode.systemName,
        combineSystems: combineSystemsListenable.value,
        tap: romTapListenable.value,
      );
  final defaults = {
    AppMode.cleaning: shared(PlayView.all),
    AppMode.gaming: shared(const PlayView()),
  };
  for (final MapEntry(key: mode, value: d) in defaults.entries) {
    playViewOf(mode).value = _read(prefs.getString(_keyOf(mode)), d);
  }
  appModeListenable
    ..removeListener(_publish)
    ..addListener(_publish);
  _publish();
}

PlayView _read(String? raw, PlayView fallback) {
  if (raw == null) return fallback;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return PlayView.fromJson(decoded, fallback);
    }
  } catch (_) {
    // Truncated, hand-edited, or written by a version that typed a field
    // differently. Startup runs before runApp, so anything thrown here would
    // take the whole app down; the defaults are always a valid fallback.
  }
  return fallback;
}

/// Persists [mode]'s choices and publishes them to listeners.
Future<void> savePlayView(PlayView view, [AppMode mode = AppMode.gaming]) async {
  playViewOf(mode).value = view;
  _publish();
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_keyOf(mode), jsonEncode(view.toJson()));
}

/// Title for a listing row: the RetroAchievements game name, falling back to
/// the file name. In play mode that fallback drops the extension and
/// `(...)`/`[...]` tags; cleaning keeps the raw name.
String listingTitle(String? raTitle, String fileName) {
  // A Switch file name is mostly bracketed title id, version and dumper tags;
  // those never belong in a title, in either mode.
  if (isSwitchFile(fileName)) {
    final clean = switchDisplayTitle(fileName);
    return gameDisplayName(raTitle, clean.isEmpty ? fileName : clean);
  }
  // Nor does what a 3DS dumper added. An update keeps saying it is one.
  if (isN3dsFile(fileName) && !isAddOn(fileName)) {
    return gameDisplayName(raTitle, lookupTitle(fileName));
  }
  if (!gamingMode) return gameDisplayName(raTitle, fileName);
  final clean = cleanRomName(fileName);
  return gameDisplayName(raTitle, clean.isEmpty ? fileName : clean);
}
