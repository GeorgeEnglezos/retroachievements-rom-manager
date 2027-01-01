import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../models/rom_result.dart';
import '../../models/scraped_game.dart';
import '../../strings.dart';
import '../atomic_write.dart';
import '../disc_grouping.dart';
import '../game_art.dart';
import '../game_lookup.dart';
import '../library.dart';
import '../log_service.dart';
import '../rom_name.dart';
import '../scan_run.dart';
import '../title_parts.dart';
import 'art_choices.dart';
import 'artwork_site.dart';
import 'rom_path_key.dart';
import 'scraped_store.dart';
import 'screenscraper.dart';
import 'thegamesdb.dart';

/// A game in the library with no cover, details or other artwork. All its files
/// on one console are together, so discs, updates and second copies take one
/// lookup.
class MissingArt {
  /// What it is called in the list.
  final String title;

  /// What to look it up as, one after the other. Just [title] when empty.
  final List<String> names;

  /// What RetroAchievements knows its file by.
  final String? md5;
  final int consoleId;
  final List<String> romPaths;

  /// What it is missing -> the ids of the sites that had none before.
  final Map<ArtKind, Set<String>> lacks;

  /// The user was offered this download after a scan before.
  final bool offered;

  const MissingArt({
    required this.title,
    this.names = const [],
    this.md5,
    required this.consoleId,
    required this.romPaths,
    this.lacks = const {ArtKind.covers: {}},
    this.offered = false,
  });

  /// This game once it has a [kind].
  MissingArt having(ArtKind kind) => MissingArt(
        title: title,
        names: names,
        md5: md5,
        consoleId: consoleId,
        romPaths: romPaths,
        lacks: {...lacks}..remove(kind),
        offered: offered,
      );
}

/// How a download ended.
class DownloadResult {
  /// How many games got each kind.
  final Map<ArtKind, int> got;

  /// Games no site had anything for.
  final int notFound;

  /// Games some site was not asked about.
  final int left;

  /// [ArtworkSite.id] -> why it stopped answering before the end.
  final Map<String, LookupStop> stops;

  const DownloadResult({
    required this.got,
    required this.notFound,
    required this.left,
    this.stops = const {},
  });
}

/// Finds the games missing artwork or details and downloads what the sites have
/// for them, each kind from the site picked for it.
/// Pictures, and which games were asked for, live in `data/thegamesdb`. So do
/// the covers the user picks by hand.
class ArtworkDownloads {
  ArtworkDownloads({
    this._baseDir,
    Library? library,
    ScrapedStore? store,
    ScreenScraper? screenScraper,
    TheGamesDb? theGamesDb,
  })  : _library = library ?? Library.instance,
        _store = store ?? ScrapedStore.instance,
        screenScraper = screenScraper ?? ScreenScraper(),
        theGamesDb = theGamesDb ?? TheGamesDb();

  static final ArtworkDownloads instance = ArtworkDownloads();

  /// The folder everything here is kept in, under the app's support folder.
  static final folder = p.join('data', 'thegamesdb');

  final Directory? _baseDir;
  final Library _library;
  final ScrapedStore _store;
  final ScreenScraper screenScraper;
  final TheGamesDb theGamesDb;

  /// The sites in use, in the order they are asked.
  List<ArtworkSite> get _sites =>
      [if (screenScraper.ready) screenScraper, theGamesDb];

  /// The kinds [choices] would download for [game].
  Iterable<ArtKind> wanted(MissingArt game, ArtChoices choices) =>
      ArtKind.values.where(
          (k) =>
              choices.kinds.contains(k) &&
              game.lacks.containsKey(k) &&
              (choices.from == null ||
                  order(k, game.consoleId, choices).isNotEmpty));

  /// The sites to ask for [kind], in order.
  List<ArtworkSite> order(ArtKind kind, int consoleId, ArtChoices choices) =>
      choices.order(kind, sitesFor(consoleId));

  /// Whether [choices] has a site left that was never asked for [kind].
  bool isNew(MissingArt game, ArtKind kind, ArtChoices choices) =>
      order(kind, game.consoleId, choices)
          .any((s) => !game.lacks[kind]!.contains(s.id));

  /// Whether a download could find anything now.
  bool get canDownload => _sites.any((s) => s.canAsk);

  /// Whether there is any site to ask.
  bool get hasSite => _sites.any((s) => s.ready);

  /// The sites in use that know [consoleId], for a search by hand.
  List<ArtworkSite> sitesFor(int? consoleId) =>
      [for (final s in _sites) if (s.ready && s.consoles.containsKey(consoleId)) s];

  /// Learns how many lookups are left where that isn't known, or was none.
  /// TheGamesDB charges one for the answer, so ask only when it is shown.
  Future<void> checkLimits() async {
    await screenScraper.load();
    for (final site in _sites) {
      if (site.ready && (site.lookupsLeft ?? 0) == 0) await site.checkLimit();
    }
  }

  /// [_asked] -> the ROM keys that site had none of that kind for, and those
  /// the user was offered.
  final _tried = <String, Set<String>>{};
  final _offered = <String>{};
  bool _loaded = false;

  Future<File> _file(String name) async {
    final base = _baseDir ?? await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, folder));
    await dir.create(recursive: true);
    return File(p.join(dir.path, name));
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file('games.json');
      if (!await f.exists()) return;
      final json = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      // A plain list is from before there was a second site.
      final tried = json['tried'];
      final bySite = tried is List
          ? {TheGamesDb.siteId: tried}
          : tried as Map<String, dynamic>;
      for (final e in bySite.entries) {
        _tried[e.key] = {...(e.value as List).cast<String>()};
      }
      _offered.addAll((json['offered'] as List).cast<String>());
    } catch (e) {
      LogService.error('ArtworkDownloads', 'load failed', err: e);
    }
  }

  Future<void> _save() async {
    try {
      await writeAtomic(
        await _file('games.json'),
        jsonEncode({
          'tried': {for (final e in _tried.entries) e.key: [...e.value]},
          'offered': [..._offered],
        }),
      );
    } catch (e) {
      LogService.error('ArtworkDownloads', 'write failed', err: e);
    }
  }

  /// Forgets everything in memory. The files are the data wipe's to delete.
  void clear() {
    _tried.clear();
    _offered.clear();
    _loaded = false;
  }

  static String _asked(ArtworkSite site, ArtKind kind) =>
      // Covers were once the only kind.
      kind == ArtKind.covers ? site.id : '${site.id}/${kind.name}';

  /// The visible games missing any kind of artwork, on the consoles the sites
  /// in use cover.
  Future<List<MissingArt>> missing() async {
    await _load();
    await _store.load();
    await screenScraper.load();
    final out = <MissingArt>[];
    for (final system in await _library.summaries()) {
      final consoleId = system.consoleId;
      final sites = [
        for (final s in _sites)
          if (s.consoles.containsKey(consoleId)) s,
      ];
      if (sites.isEmpty) continue;
      final games = await _library.gamesFor(system.systemPath);
      final roms = [
        for (final g in games) romFromEntry(g, consoleId: consoleId),
      ];
      // RetroAchievements has the rest of these; opening the game fetches it.
      final unopened = {
        for (final g in games)
          if (g.matched && g.gameInfo == null) g.filePath,
      };
      // A scan only brings the icon. The screens come with the rest of the
      // pictures, when the game is opened.
      bool screensToCome(RomResult rom) =>
          rom.status == RomStatus.supported &&
          rom.thumbArt != null &&
          rom.boxArt == null &&
          rom.imageIngame == null &&
          rom.imageTitle == null;
      Iterable<ArtKind> lacking(RomResult rom) => [
            if (!_hasCover(rom)) ArtKind.covers,
            if (!unopened.contains(rom.filePath)) ...[
              if (!_hasDetails(rom)) ArtKind.details,
              if (!screensToCome(rom)) ...[
                if (!_hasScreenshot(rom)) ArtKind.screenshots,
                if (rom.imageTitle == null && !_hasImage(rom, const ['title']))
                  ArtKind.titleScreens,
              ],
            ],
            if (!_hasImage(rom, const ['box3d'])) ArtKind.boxes3d,
            if (!_hasImage(rom, const ['media', 'support'])) ArtKind.media,
            if (!_hasImage(rom, const ['fanart'])) ArtKind.fanArt,
            if (!_hasImage(rom, const ['marquee', 'wheel'])) ArtKind.logos,
          ].where((k) => sites.any((s) => s.offers(k)));
      final shared = <ScrapedGame>[];
      final families = _families(groupDiscs(roms));
      for (final family in families) {
        shared.addAll(_fromEachOther(family, lacking));
      }
      if (shared.isNotEmpty) {
        await _store.putAll({ScrapedStore.sharedId: shared});
      }
      for (final family in families) {
        final kinds = {
          for (final group in family.groups) ...lacking(group.representative),
        };
        if (kinds.isEmpty) continue;
        final files = [for (final g in family.groups) ...g.discs];
        final keys = [for (final f in files) romPathKey(f.filePath)];
        final known = [
          for (final f in files)
            if (f.status == RomStatus.supported && !unopened.contains(f.filePath))
              ...raTitles(f.gameTitle ?? ''),
        ];
        final names = {
          // "Racer ~ Racer World" is one game with two names.
          if (known.isEmpty || !isTaggedHack(files.first.fileName))
            ...family.title.split(' ~ '),
          ...known,
        };
        // Written another way it is still the same name.
        final seen = <String>{};
        names.retainWhere((n) => seen.add(titleKey(n)));
        out.add(MissingArt(
          title: family.title,
          names: [...names],
          md5: files.map((f) => f.md5Hash).nonNulls.firstOrNull,
          consoleId: consoleId!,
          romPaths: [for (final f in files) f.filePath],
          lacks: {
            // In the order they are shown and asked for.
            for (final k in ArtKind.values)
              if (kinds.contains(k))
                k: {
                  for (final s in sites)
                    if (keys.every((key) => _hasTried(s, k, key))) s.id,
                },
          },
          offered: keys.every(_offered.contains),
        ));
      }
    }
    return out;
  }

  /// The listings of one console by game: a second copy, or an update that isn't
  /// with its game in the list, goes to the game it belongs to. Files that
  /// RetroAchievements has as different games stay apart, whatever they are
  /// called: a hack is often named after its original.
  static List<({String title, List<DiscGroup> groups})> _families(
      List<DiscGroup> groups) {
    String titleOf(DiscGroup g) => g.isTitle
        ? titleName([for (final d in g.discs) d.filePath])
        : lookupTitle(g.representative.fileName);
    // Words, so an update for "Racer" isn't taken for one of "Racers".
    List<String> words(String title) => [
          for (final w in title.split(RegExp(r'\s+')))
            if (titleKey(w) case final key
                when key.isNotEmpty && key != 'the')
              key,
        ];
    final families = <String, ({String title, List<DiscGroup> groups})>{};
    void add(String key, String title, DiscGroup g) =>
        (families[key] ??= (title: title, groups: [])).groups.add(g);
    final addOns = <DiscGroup>[];
    for (final g in groups) {
      if (!g.isTitle && isAddOn(g.representative.fileName)) {
        addOns.add(g);
        continue;
      }
      final title = titleOf(g), key = titleKey(title);
      final rom = g.representative;
      add(key.isEmpty ? rom.filePath : '$key ${rom.gameId ?? ''}', title, g);
    }
    final games = {
      for (final e in families.entries) e.key: words(e.value.title),
    };
    for (final g in addOns) {
      final title = titleOf(g), mine = words(title);
      // "Racer Update" also belongs to "Racer 3D", if nothing else fits.
      final fits = mine.isEmpty
          ? const <String>[]
          : [
              for (final e in games.entries)
                if (listEquals(e.value.take(mine.length).toList(), mine)) e.key,
            ];
      final same = fits.where((k) => games[k]!.length == mine.length);
      final key = same.firstOrNull ??
          (fits.length == 1 ? fits.single : '${titleKey(title)} ');
      add(key.trim().isEmpty ? g.representative.filePath : key, title, g);
    }
    return [...families.values];
  }

  /// What the files of one game can take from each other, without a lookup.
  Iterable<ScrapedGame> _fromEachOther(
      ({String title, List<DiscGroup> groups}) family,
      Iterable<ArtKind> Function(RomResult) lacking) sync* {
    for (final group in family.groups) {
      final others = [
        for (final g in family.groups)
          for (final rom in g.discs)
            if (rom != group.representative) ?_store.get(rom.filePath),
      ];
      if (others.isEmpty) continue;
      // Not the cover picked by hand: taking it back would not reach the copies.
      final found = others.reduce((a, b) => a.filledFrom(b));
      final all = found.copyWith(
          images: {...found.images}..remove(ScrapedStore.chosenId));
      final images = {
        for (final kind in lacking(group.representative))
          ?kind.image: ?(kind == ArtKind.covers ? all.cover : all.images[kind.image]),
      };
      final details = all.hasDetails &&
          lacking(group.representative).contains(ArtKind.details);
      if (images.isEmpty && !details) continue;
      final part = details
          ? all.copyWith(images: images)
          : ScrapedGame.untitled('', images: images);
      for (final rom in group.discs) {
        yield part.copyWith(romPath: rom.filePath);
      }
    }
  }

  bool _hasTried(ArtworkSite site, ArtKind kind, String key) =>
      _tried[_asked(site, kind)]?.contains(key) ?? false;

  bool _hasDetails(RomResult rom) =>
      [rom.developer, rom.publisher, rom.genre, rom.released]
          .any((d) => d != null && d.isNotEmpty) ||
      (_store.get(rom.filePath)?.hasDetails ?? false);

  bool _hasImage(RomResult rom, List<String> keys) =>
      keys.any(_store.get(rom.filePath)?.images.containsKey ?? (_) => false);

  bool _hasScreenshot(RomResult rom) =>
      (rom.imageIngame ?? rom.imageTitle) != null ||
      _hasImage(rom, const ['screenshot']);

  /// Whether a listing has a cover to show. Fan art and the like stand in for
  /// one in RomThumb, but the game still wants its own.
  bool _hasCover(RomResult rom) =>
      (rom.status == RomStatus.supported &&
          (rom.thumbArt ?? rom.boxArt) != null) ||
      (_store.get(rom.filePath)?.images.keys.any((k) => 
              !_notCovers.contains(k) && !k.startsWith(ScrapedGame.added)) ??
          false);
  static const _notCovers = {'screenshot', 'title', 'fanart', 'marquee', 'wheel', 'media', 'support', 'video', ScrapedGame.icon};

  /// Remembers that the user was asked about [games], so the next scan only
  /// asks about new ones.
  Future<void> markOffered(Iterable<MissingArt> games) async {
    await _load();
    _offered.addAll([for (final g in games) ..._keys(g)]);
    await _save();
  }

  static Iterable<String> _keys(MissingArt game) =>
      game.romPaths.map(romPathKey);

  /// Every cover the sites have for games that could be [title], and why a site
  /// could not say. With none, it tries again without the last word, up to three
  /// times: a hack is often called what its game is, and then some.
  Future<({List<FoundCover> covers, Map<String, LookupStop> stops})> findCovers(
      String title, int? consoleId) async {
    final covers = <FoundCover>[];
    final stops = <String, LookupStop>{};
    final sites = sitesFor(consoleId);
    var words = title.trim().split(RegExp(r'\s+'));
    for (var i = 0; i <= 3 && words.isNotEmpty; i++) {
      for (final site in sites) {
        if (stops.containsKey(site.id)) continue;
        try {
          covers.addAll(await site.covers(words.join(' '), consoleId!));
        } on LookupStopped catch (e) {
          stops[site.id] = e.reason;
        }
      }
      if (covers.isNotEmpty || stops.length == sites.length) break;
      words = words.sublist(0, words.length - 1);
      while (words.isNotEmpty && titleKey(words.last).isEmpty) {
        words.removeLast(); // A dash.
      }
    }
    // The game itself before its sequels, whichever site has it.
    final wanted = titleKey(title);
    bool exact(FoundCover c) => titleKey(c.title) == wanted;
    return (
      covers: [...covers.where(exact), ...covers.where((c) => !exact(c))],
      stops: stops,
    );
  }

  /// The picture of [cover], or null when it can't be had.
  Future<List<int>?> picture(FoundCover cover) async {
    try {
      return await _sites
          .where((s) => s.id == cover.site)
          .firstOrNull
          ?.picture(cover.url);
    } on LookupStopped {
      return null;
    }
  }

  /// Whether the user picked the cover of the game at [romPath].
  bool hasChosen(String romPath) =>
      _store.get(romPath)?.chosenCover != null;

  /// Shows [picture] as the cover of the game made up of [romPaths], before
  /// anything RetroAchievements or an app has. [extension] is ".png" or alike.
  Future<void> setCover(
      List<String> romPaths, List<int> picture, String extension) async {
    await _store.load();
    // A new name each time: pictures are remembered by their path.
    final file = await _file(
        'chosen_${DateTime.now().microsecondsSinceEpoch}$extension');
    await file.writeAsBytes(picture, flush: true);
    final before = _chosen(romPaths);
    await _store.putAll({
      ScrapedStore.chosenId: [
        for (final path in romPaths)
          ScrapedGame.untitled(path, images: {ScrapedGame.chosen: file.path}),
      ],
    });
    await _deleteUnused(before);
  }

  /// Goes back to the cover the game had before [setCover].
  Future<void> resetCover(List<String> romPaths) async {
    await _store.load();
    final before = _chosen(romPaths);
    await _store.remove(ScrapedStore.chosenId, romPaths);
    await _deleteUnused(before);
  }

  /// Makes [picture], one the game has, the icon of the game made up of
  /// [romPaths]: lists, Home and new shortcuts show it before any other.
  Future<void> setIcon(List<String> romPaths, ArtSource picture) =>
      _store.putAll({
        ScrapedStore.iconId: [
          for (final path in romPaths)
            ScrapedGame.untitled(path, images: {
              ScrapedGame.icon:
                  picture.file ?? '${ScrapedGame.raPrefix}${picture.raPath}',
            }),
        ],
      });

  /// Goes back to the icon the order in Settings gives.
  Future<void> resetIcon(List<String> romPaths) =>
      _store.remove(ScrapedStore.iconId, romPaths);

  /// Copies [picture] next to the other pictures of the game and makes it its
  /// icon. [extension] is ".png" or alike.
  Future<void> addPicture(
      List<String> romPaths, List<int> picture, String extension) async {
    final name =
        '${ScrapedGame.added}${DateTime.now().microsecondsSinceEpoch}';
    final file = await _file('$name$extension');
    await file.writeAsBytes(picture, flush: true);
    // Each is an app of its own, so one can go without the others.
    await _store.putAll({
      name: [
        for (final path in romPaths)
          ScrapedGame.untitled(path, images: {name: file.path}),
      ],
    });
    await setIcon(romPaths, (file: file.path, raPath: null));
  }

  /// Takes back what [addPicture] added at [file].
  Future<void> removePicture(List<String> romPaths, String file) async {
    await _store.load();
    await _store.remove(p.basenameWithoutExtension(file), romPaths);
    await resetIcon([
      for (final path in romPaths)
        if (_store.get(path)?.images[ScrapedGame.icon] == file) path,
    ]);
    await _deleteUnused({file});
  }

  Set<String> _chosen(List<String> romPaths) =>
      {for (final path in romPaths) ?_store.get(path)?.chosenCover};

  Future<void> _deleteUnused(Set<String> pictures) async {
    for (final path in pictures) {
      if (_store.uses(path)) continue;
      try {
        await File(path).delete();
      } on FileSystemException catch (e) {
        LogService.error('ArtworkDownloads', 'old cover not deleted', err: e);
      }
    }
  }

  /// Downloads what [choices] wants for [games], showing progress in the scan
  /// bar, which can stop it. What arrived before a stop is kept. A site that
  /// stops answering leaves the rest to the next one, where one is allowed.
  Future<DownloadResult> download(List<MissingArt> games,
      [ArtChoices choices = const ArtChoices()]) async {
    await _load();
    await screenScraper.load();
    // As at the start: a refused sign-in takes its site out of [_sites], and
    // the games it was not asked about must wait, not count as not found.
    final inUse = _sites;
    final sites = {
      for (final k in choices.kinds) ...choices.order(k, inUse),
    };
    final run = ScanRun()
      ..start(total: games.length, title: ArtworkStrings.downloading);
    var notFound = 0, finished = 0, done = 0;
    final got = <ArtKind, int>{};
    final stops = <String, LookupStop>{};
    var fresh = <String, List<ScrapedGame>>{};
    // One lookup answers for every kind.
    final answers = <(String, MissingArt), OnlineGame?>{};
    Future<OnlineGame?> look(ArtworkSite site, MissingArt game) async {
      var md5 = game.md5;
      for (final title in game.names.isEmpty ? [game.title] : game.names) {
        final found = await site.find(title, game.consoleId, md5: md5);
        if (found != null) return found;
        md5 = null; // Looked for already.
      }
      return null;
    }

    Future<void> keep() async {
      if (fresh.isNotEmpty) await _store.putAll(fresh);
      fresh = {};
      await _save();
    }

    /// Whether [site] had a [kind] for [game]. Only that is kept, so each kind
    /// shows what the site picked for it said.
    Future<bool> from(ArtworkSite site, MissingArt game, ArtKind kind) async {
      final ask = (site.id, game);
      if (!answers.containsKey(ask)) answers[ask] = await look(site, game);
      final found = answers[ask];
      if (found == null) return false;
      final ScrapedGame part;
      if (kind.image case final image?) {
        File? file;
        for (final picture in await found.pictures(kind)) {
          final bytes = await site.picture(picture.url);
          if (bytes == null) continue;
          file = await _file(picture.file);
          await file.writeAsBytes(bytes, flush: true);
          break;
        }
        if (file == null) return false;
        part = ScrapedGame.untitled('', images: {image: file.path});
      } else {
        part = await found.details();
        if (!part.hasDetails) return false;
      }
      (fresh[site.id] ??= []).addAll([
        for (final path in game.romPaths) part.copyWith(romPath: path),
      ]);
      return true;
    }

    try {
      for (final game in games) {
        if (run.cancelled || sites.every((s) => stops.containsKey(s.id))) break;
        run.relabel(game.title);
        final keys = _keys(game);
        bool wasAsked(ArtworkSite s, ArtKind k) =>
            keys.every((key) => _hasTried(s, k, key));
        final asks = {
          for (final k in wanted(game, choices))
            k: choices.order(k, [
              for (final s in inUse)
                if (s.consoles.containsKey(game.consoleId)) s,
            ]),
        };
        // Not again, unless there is nothing new and the user retries.
        final again =
            asks.entries.every((e) => e.value.every((s) => wasAsked(s, e.key)));
        var any = false, skipped = false;
        for (final MapEntry(key: kind, value: order) in asks.entries) {
          var has = false, missed = false;
          for (final site in order) {
            if (!again && wasAsked(site, kind)) continue;
            if (stops.containsKey(site.id)) {
              missed = true;
              continue;
            }
            try {
              has = await from(site, game, kind);
            } on LookupStopped catch (e) {
              stops[site.id] = e.reason;
              missed = true;
              continue;
            }
            final tried = _tried[_asked(site, kind)] ??= {};
            has ? tried.removeAll(keys) : tried.addAll(keys);
            if (has) break;
          }
          if (has) {
            got[kind] = (got[kind] ?? 0) + 1;
            any = true;
          } else if (missed) {
            skipped = true;
          }
        }
        if (!skipped) {
          finished++;
          if (!any) notFound++;
        }
        run.tick();
        // The store writes its whole file, so not after every game.
        if (++done % 20 == 0) await keep();
      }
    } on FileSystemException catch (e) {
      LogService.error('ArtworkDownloads', 'cannot save a picture', err: e);
    } finally {
      await keep();
      run.stop();
    }
    return DownloadResult(
      got: got,
      notFound: notFound,
      left: games.length - finished,
      stops: stops,
    );
  }
}
