import 'package:material_ui/material_ui.dart';

import '../services/console_map.dart';
import '../services/library.dart';
import '../services/scan_progress.dart';
import '../services/scan_run.dart';
import '../services/scraper/art_choices.dart';
import '../services/scraper/artwork_download.dart';
import '../services/scraper/artwork_site.dart';
import '../services/scraper/scraped_store.dart';
import '../services/scraper/screenscraper.dart';
import '../services/scraper/thegamesdb.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'change_cover_dialog.dart';
import 'lookup_stop_text.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';
import 'ui/ui_dropdown.dart';
import 'ui/ui_focusable.dart';

TextStyle _muted(BuildContext context) => context.ui.body
    .copyWith(fontSize: 13, height: 18 / 13, color: context.ui.muted);

TextStyle _bold(BuildContext context) =>
    context.ui.body.copyWith(fontWeight: FontWeight.w600);

int _lacking(List<MissingArt> games, ArtKind kind) =>
    games.where((g) => g.lacks.containsKey(kind)).length;

/// Console id -> its games, the console with the most first.
List<MapEntry<int, List<MissingArt>>> _byConsole(Iterable<MissingArt> games) {
  final out = <int, List<MissingArt>>{};
  for (final g in games) {
    out.putIfAbsent(g.consoleId, () => []).add(g);
  }
  return out.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
}

/// The words for each kind: its row, what a game without it lacks, how
/// [ArtworkStrings.miss] refers to it, and how many came.
const _words = <ArtKind,
    ({String name, String lack, String it, String Function(int) got})>{
  ArtKind.covers: (
    name: ArtworkStrings.covers,
    lack: ArtworkStrings.aCover,
    it: ArtworkStrings.one,
    got: ArtworkStrings.gotCovers,
  ),
  ArtKind.details: (
    name: ArtworkStrings.details,
    lack: ArtworkStrings.someDetails,
    it: ArtworkStrings.them,
    got: ArtworkStrings.gotDetails,
  ),
  ArtKind.screenshots: (
    name: ArtworkStrings.screenshots,
    lack: ArtworkStrings.aScreenshot,
    it: ArtworkStrings.one,
    got: ArtworkStrings.gotScreenshots,
  ),
  ArtKind.titleScreens: (
    name: ArtworkStrings.titleScreens,
    lack: ArtworkStrings.aTitleScreen,
    it: ArtworkStrings.one,
    got: ArtworkStrings.gotTitleScreens,
  ),
  ArtKind.boxes3d: (
    name: ArtworkStrings.boxes3d,
    lack: ArtworkStrings.a3dBox,
    it: ArtworkStrings.one,
    got: ArtworkStrings.got3dBoxes,
  ),
  ArtKind.media: (
    name: ArtworkStrings.media,
    lack: ArtworkStrings.someMedia,
    it: ArtworkStrings.one,
    got: ArtworkStrings.gotMedia,
  ),
  ArtKind.fanArt: (
    name: ArtworkStrings.fanArt,
    lack: ArtworkStrings.someFanArt,
    it: ArtworkStrings.it,
    got: ArtworkStrings.gotFanArt,
  ),
  ArtKind.logos: (
    name: ArtworkStrings.logos,
    lack: ArtworkStrings.aLogo,
    it: ArtworkStrings.one,
    got: ArtworkStrings.gotLogos,
  ),
};

/// What the user left ticked.
typedef _Chosen = ({List<MissingArt> games, ArtChoices choices});

String _consoleName(int id) => ConsoleMap.nameFor(id) ?? '';

/// Downloads what was [chosen] and says how it went, wherever the user is by
/// then.
Future<void> _download(BuildContext context, ArtworkDownloads downloads,
    _Chosen chosen) async {
  if (ScanRun.busy) return;
  final messenger = ScaffoldMessenger.of(context);
  final result = await downloads.download(chosen.games, chosen.choices);
  messenger.showSnackBar(SnackBar(
    content: Text(_summary(result)),
    duration: const Duration(seconds: 8),
  ));
}

String _summary(DownloadResult r) => [
      if (r.got.isNotEmpty)
        ArtworkStrings.downloaded([
          for (final k in ArtKind.values)
            if (r.got[k] case final n?) _words[k]!.got(n),
        ]),
      if (r.notFound > 0) ArtworkStrings.foundNothing(r.notFound),
      if (r.stops[ScreenScraper.siteId] case final stop?)
        lookupStopText(ScreenScraper.siteId, stop),
      if (r.stops[TheGamesDb.siteId] case final stop?)
        lookupStopText(TheGamesDb.siteId, stop,
            usedUp: ArtworkStrings.limitReached(r.left))
      else if (r.left > 0)
        r.stops.isEmpty
            ? ArtworkStrings.stopped(r.left)
            : ArtworkStrings.willWait(r.left),
    ].join(' ');

/// How many TheGamesDB lookups are left, in words, once it has said.
String? _lookups(TheGamesDb source) => source.key.isEmpty
    ? ArtworkStrings.noKey
    : source.lookupsLeft == null
        ? null
        : ArtworkStrings.lookupsLeft(source.lookupsLeft!, source.renewsIn);

/// Settings, under Artwork import: how many games miss each kind of artwork, and
/// the sites to download it from.
class ArtworkDownloadSection extends StatefulWidget {
  final ArtworkDownloads? downloads;
  final Library? library;

  const ArtworkDownloadSection({super.key, this.downloads, this.library});

  @override
  State<ArtworkDownloadSection> createState() => _ArtworkDownloadSectionState();
}

class _ArtworkDownloadSectionState extends State<ArtworkDownloadSection> {
  late final _downloads = widget.downloads ?? ArtworkDownloads.instance;
  late final _changes = Listenable.merge([
    widget.library ?? Library.instance,
    ScrapedStore.instance,
    ScanProgress.instance,
    _downloads.screenScraper,
  ]);

  /// Null until counted.
  List<MissingArt>? _missing;
  ArtChoices _choices = const ArtChoices();
  bool _counting = false;
  bool _stale = true;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_changed);
  }

  @override
  void dispose() {
    _changes.removeListener(_changed);
    super.dispose();
  }

  // The shell keeps Settings mounted behind the other tabs. Counting, and
  // asking the site for the limit, wait until it is on screen.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = Visibility.of(context);
    _count();
  }

  void _changed() {
    _stale = true;
    // A run reports many times a second; its button only has to go grey.
    if (mounted) setState(() {});
    _count();
  }

  Future<void> _count() async {
    if (!_visible || !_stale || _counting || ScanRun.busy) return;
    _counting = true;
    _stale = false;
    final site = _downloads.screenScraper;
    final choices = await ArtChoices.load();
    var missing = await _downloads.missing();
    final ready = site.ready;
    // Asking can cost a lookup, so not when there is nothing to download.
    if (missing.isNotEmpty) await _downloads.checkLimits();
    // Without ScreenScraper, other games count as not found before.
    if (site.ready != ready) missing = await _downloads.missing();
    _counting = false;
    if (!mounted) return;
    setState(() {
      _missing = missing;
      _choices = choices;
    });
    await _count();
  }

  /// Opens the window for [games], for one [site] or for all of them.
  Future<void> _choose(List<MissingArt> games, {ArtworkSite? site}) async {
    final chosen = await _chooseGames(
        context, _downloads, games, _choices.onlyFrom(site?.id));
    final choices = await ArtChoices.load();
    if (!mounted) return;
    setState(() => _choices = choices);
    if (chosen != null) await _download(context, _downloads, chosen);
  }

  /// A site, what is left of its lookups, and the button to download from it.
  Widget _siteRow(ArtworkSite site, String status, {required bool primary}) {
    final missing = _missing ?? const <MissingArt>[];
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(siteName(site.id), style: _bold(context)),
        Text(status, style: _muted(context)),
      ],
    );
    final button = site.ready && missing.isNotEmpty
        ? UiButton(
            icon: Icons.download_outlined,
            label: ArtworkStrings.downloadFrom(siteName(site.id)),
            tooltip: ArtworkStrings.downloadFromHelp,
            variant:
                primary ? UiButtonVariant.primary : UiButtonVariant.secondary,
            onPressed: !site.canAsk || ScanRun.busy
                ? null
                : () => _choose(missing, site: site),
          )
        : null;
    return _ruledRow(
      button == null
          ? text
          : context.hasSideMenuLayout
              ? Row(children: [
                  Expanded(child: text),
                  const SizedBox(width: 12),
                  // As wide as the other site's.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 268),
                    child: button,
                  ),
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [text, const SizedBox(height: 8), button],
                ),
    );
  }

  Widget _ruledRow(Widget child) => Container(
        decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.ui.hairline))),
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    final all = _missing;
    final theGamesDb = _downloads.theGamesDb;
    final screenScraper = _downloads.screenScraper;
    final both = screenScraper.canAsk && theGamesDb.canAsk;
    final byHand = all == null || _downloads.canDownload
        ? 0
        : all.where((g) => _downloads.wanted(g, _choices).isNotEmpty).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all != null)
          _ruledRow(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                all.isEmpty
                    ? ArtworkStrings.allCovered
                    : ArtworkStrings.stillMissing,
                style: _bold(context),
              ),
              if (all.isNotEmpty) ...[
                Text(ArtworkStrings.stillMissingHelp, style: _muted(context)),
                const SizedBox(height: 6),
                _MissingTable([
                  for (final kind in ArtKind.values)
                    if (_lacking(all, kind) case final n when n > 0)
                      (_words[kind]!.name, n),
                ]),
              ],
            ],
          )),
        if (screenScraper.available)
          _siteRow(
            screenScraper,
            screenScraper.signInRefused
                ? ArtworkStrings.refusedHere
                : screenScraper.ready
                    ? ArtworkStrings.connectedToday(screenScraper.lookupsLeft)
                    : ArtworkStrings.notConnected,
            primary: !both,
          ),
        _siteRow(
          theGamesDb,
          [
            if (theGamesDb.canAsk) ArtworkStrings.noSignIn,
            ?_lookups(theGamesDb),
          ].join(' '),
          primary: !both,
        ),
        if (all != null && all.isNotEmpty && (both || byHand > 0)) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: UiButton(
              icon: both ? Icons.download_outlined : Icons.list,
              // Without lookups the list is still there to set covers by hand.
              label: both
                  ? ArtworkStrings.downloadBoth
                  : ArtworkStrings.showMissing(byHand),
              tooltip: both ? ArtworkStrings.downloadBothHelp : null,
              variant:
                  both ? UiButtonVariant.primary : UiButtonVariant.secondary,
              onPressed: ScanRun.busy ? null : () => _choose(all),
            ),
          ),
        ],
      ],
    );
  }
}

/// How many games still miss each kind, two kinds to a line where they fit.
class _MissingTable extends StatelessWidget {
  final List<(String, int)> counts;
  const _MissingTable(this.counts);

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        // Keeps each number near its name.
        constraints: const BoxConstraints(maxWidth: 560),
        child: LayoutBuilder(builder: (context, box) {
          final across = box.maxWidth < 440 ? 1 : 2;
          return Column(children: [
            for (var i = 0; i < counts.length; i += across)
              Row(children: [
                for (var j = i; j < i + across; j++) ...[
                  if (j > i) const SizedBox(width: 28),
                  Expanded(
                    child: j < counts.length
                        ? _cell(context, counts[j], first: i == 0)
                        : const SizedBox.shrink(),
                  ),
                ],
              ]),
          ]);
        }),
      );

  Widget _cell(BuildContext context, (String, int) count,
      {required bool first}) {
    final ui = context.ui;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: first
            ? null
            : BoxDecoration(
                border: Border(top: BorderSide(color: ui.hairline))),
        child: Row(children: [
          Expanded(child: Text(count.$1, style: ui.body)),
          Text(ArtworkStrings.number(count.$2),
              style: ui.mono.copyWith(fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

/// Offers after a scan to download artwork for the games that have no cover and
/// were not offered before. Says nothing when there are none, or nothing can be
/// downloaded now.
Future<void> offerArtworkDownload(BuildContext context,
    {ArtworkDownloads? downloads}) async {
  downloads ??= ArtworkDownloads.instance;
  final choices = await ArtChoices.load();
  if (!choices.kinds.contains(ArtKind.covers)) return;
  // Only for covers: old games without, say, fan art would come up every time.
  final games = [
    for (final g in await downloads.missing())
      if (!g.offered &&
          g.lacks.containsKey(ArtKind.covers) &&
          downloads.isNew(g, ArtKind.covers, choices))
        g,
  ];
  if (games.isEmpty) return;
  await downloads.checkLimits();
  if (!downloads.canDownload || !context.mounted) return;
  final chosen = await _chooseGames(context, downloads, games, choices);
  await downloads.markOffered(games);
  if (chosen != null && context.mounted) {
    await _download(context, downloads, chosen);
  }
}

/// Whether something [choices] wants for [game] was not looked for before.
bool _isFresh(ArtworkDownloads downloads, MissingArt game, ArtChoices choices) =>
    downloads
        .wanted(game, choices)
        .any((k) => downloads.isNew(game, k, choices));

/// Asks what to download for [games] and from where, starting from [choices].
/// Null when the user would rather not download.
Future<_Chosen?> _chooseGames(BuildContext context, ArtworkDownloads downloads,
        List<MissingArt> games, ArtChoices choices) =>
    showDialog<_Chosen>(
      context: context,
      builder: (_) => _DownloadDialog(
          games: games, downloads: downloads, choices: choices),
    );

/// One row per kind of artwork with the site to take it from, and behind
/// "Choose games" the games themselves.
class _DownloadDialog extends StatefulWidget {
  final List<MissingArt> games;
  final ArtworkDownloads downloads;
  final ArtChoices choices;
  const _DownloadDialog(
      {required this.games, required this.downloads, required this.choices});

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  late var _choices = widget.choices;
  late var _games = [
    for (final g in widget.games)
      if (_site?.consoles.containsKey(g.consoleId) ?? true) g,
  ];

  /// The only site to download from this time, or null for all.
  late final _site = [_downloads.screenScraper, _downloads.theGamesDb]
      .where((s) => s.id == widget.choices.from)
      .firstOrNull;

  /// Without lookups there are only covers to set by hand.
  late final _offline = !widget.downloads.canDownload;
  late bool _choosing = _offline;

  /// The games ticked or cleared by hand, by their first file.
  final _byHand = <String, bool>{};

  /// The consoles whose games are listed.
  late final _open = {
    // A short first one shows what is inside the others.
    for (final s in _byConsole(_listed).take(1))
      if (s.value.length <= 20) s.key,
  };

  ArtworkDownloads get _downloads => widget.downloads;

  /// The games missing something ticked.
  List<MissingArt> get _listed => [
        for (final g in _games)
          if (_downloads.wanted(g, _choices).isNotEmpty) g,
      ];

  /// What no site had last time stays out, unless there is nothing else.
  Set<MissingArt> _tickedOf(List<MissingArt> listed) {
    final fresh = {
      for (final g in listed)
        if (_isFresh(_downloads, g, _choices)) g,
    };
    return {
      for (final g in listed)
        if (_byHand[g.romPaths.first] ?? (fresh.isEmpty || fresh.contains(g))) g,
    };
  }

  void _choose(ArtChoices choices) {
    setState(() => _choices = choices);
    choices.save();
  }

  void _tick(Iterable<MissingArt> games, bool on) => setState(() {
        for (final g in games) {
          _byHand[g.romPaths.first] = on;
        }
      });

  Future<void> _setCover(MissingArt game) async {
    final changed = await showChangeCover(
      context,
      title: game.title,
      consoleId: game.consoleId,
      romPaths: game.romPaths,
      downloads: _downloads,
    );
    if (!changed || !mounted) return;
    setState(() {
      _games = [
        for (final g in _games) g == game ? g.having(ArtKind.covers) : g,
      ]..removeWhere((g) => g.lacks.isEmpty);
      if (_listed.isEmpty) _choosing = false;
    });
    if (_games.isEmpty || (_offline && !_choosing)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final listed = _listed;
    final ticked = _tickedOf(listed);
    if (_choosing) {
      return UiDialog(
        title: ArtworkStrings.chooseGames,
        width: 560,
        actions: [
          UiButton(
            label: ArtworkStrings.done,
            onPressed: () => _offline
                ? Navigator.pop(context)
                : setState(() => _choosing = false),
          ),
        ],
        child: _gameList(listed, ticked),
      );
    }
    final chosen = [
      for (final g in listed)
        if (ticked.contains(g)) g,
    ];
    final canStart = chosen.any((g) => _downloads
        .wanted(g, _choices)
        .any((k) => _downloads.order(k, g.consoleId, _choices).any((s) => s.canAsk)));
    final note = _note(chosen);
    final leftOut = listed
        .where((g) =>
            !ticked.contains(g) &&
            !_byHand.containsKey(g.romPaths.first) &&
            !_isFresh(_downloads, g, _choices))
        .length;
    return UiDialog(
      title: _site == null
          ? ArtworkStrings.windowTitle
          : ArtworkStrings.downloadFrom(siteName(_site.id)),
      width: 560,
      actions: [
        UiButton(
          label: ArtworkStrings.notNow,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label: ArtworkStrings.downloadFor(chosen.length),
          onPressed: canStart
              ? () => Navigator.pop(context, (games: chosen, choices: _choices))
              : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final kind in ArtKind.values)
            if (_site?.offers(kind) ?? true) _kindRow(kind),
          _ruled(
            vertical: 9, // As high as the rows above.
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ArtworkStrings.gamesRow, style: context.ui.body),
                      Text(
                          [
                            ArtworkStrings.chosenOf(
                                chosen.length, listed.length),
                            if (leftOut > 0) ArtworkStrings.leftOut(leftOut),
                          ].join('\n'),
                          style: _muted(context)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                UiButton(
                  icon: Icons.checklist,
                  label: ArtworkStrings.chooseGames,
                  tooltip: ArtworkStrings.chooseGamesHelp,
                  variant: UiButtonVariant.secondary,
                  onPressed: listed.isEmpty
                      ? null
                      : () => setState(() => _choosing = true),
                ),
              ],
            ),
          ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(note, style: _muted(context)),
            ),
        ],
      ),
    );
  }

  /// What the user should know about the sites before starting.
  String _note(List<MissingArt> chosen) {
    final screenScraper = _downloads.screenScraper;
    final theGamesDb = _downloads.theGamesDb;
    // One lookup for a game's cover and details, one more for the rest.
    var needed = 0;
    for (final g in chosen) {
      final there = _downloads.wanted(g, _choices).where((k) =>
          _downloads
              .order(k, g.consoleId, _choices)
              .where((s) => s.canAsk || s == theGamesDb)
              .firstOrNull ==
          theGamesDb);
      if (there.isEmpty) continue;
      needed++;
      if (there.any((k) => k != ArtKind.covers && k != ArtKind.details)) {
        needed++;
      }
    }
    final left = theGamesDb.lookupsLeft;
    return [
      if (_site == theGamesDb)
        ...const <String>[]
      else if (screenScraper.available && !screenScraper.ready)
        ArtworkStrings.signInHint
      else if (screenScraper.ready && !screenScraper.canAsk)
        ArtworkStrings.dayUsedUp,
      if (needed > 0)
        if (left != null && left > 0 && left < needed)
          ArtworkStrings.notEnough(left)
        else if (_lookups(theGamesDb) case final text?)
          ArtworkStrings.onTheGamesDb(text),
    ].join(' ');
  }

  Widget _kindRow(ArtKind kind) {
    final words = _words[kind]!;
    final lacking = _lacking(_games, kind);
    final signedIn = _downloads.screenScraper.ready;
    final atBoth = _downloads.theGamesDb.offers(kind);
    final usable = signedIn || atBoth;
    final named = _site == null;
    const first = ScreenScraper.siteId, second = TheGamesDb.siteId;
    // Without a choice the site is only named. The pick is kept for later.
    final both = named && signedIn && atBoth;
    final only = ArtworkStrings.siteOnly(siteName(atBoth ? second : first));
    final wide = context.hasSideMenuLayout;
    final row = UiCheckRow(
      value: usable && _choices.kinds.contains(kind),
      title: words.name,
      subtitle: usable
          ? [
              ArtworkStrings.miss(lacking, words.it),
              if (!both && !wide && named) only,
            ].join('\n')
          : ArtworkStrings.needsScreenScraper,
      onChanged: usable ? (on) => _choose(_choices.tick(kind, on)) : null,
    );
    if (!both) {
      return _ruled(
        child: Row(children: [
          Expanded(child: row),
          if (wide && usable && named) ...[
            const SizedBox(width: 12),
            // In line with the words in the dropdowns.
            Container(
              width: 190,
              height: context.controlHeight,
              padding: const EdgeInsets.only(left: 13),
              alignment: Alignment.centerLeft,
              child: Text(only, style: context.ui.body),
            ),
          ],
        ]),
      );
    }
    final sites = UiDropdown<SitePick>(
      expand: true,
      value: _choices.pick(kind),
      items: [
        for (final only in [false, true])
          for (final id in [first, second])
            (
              value: (site: id, only: only),
              label: only
                  ? ArtworkStrings.siteOnly(siteName(id))
                  : ArtworkStrings.siteFirst(siteName(id)),
            ),
      ],
      onChanged: (pick) => _choose(_choices.withPick(kind, pick)),
    );
    return _ruled(
      child: wide
          ? Row(children: [
              Expanded(child: row),
              const SizedBox(width: 12),
              SizedBox(width: 190, child: sites),
            ])
          : Column(children: [
              row,
              // Under the title, past the tick box.
              Padding(
                padding: const EdgeInsets.only(left: 30, bottom: 4),
                child: sites,
              ),
            ]),
    );
  }

  Widget _gameList(List<MissingArt> listed, Set<MissingArt> ticked) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final MapEntry(key: console, value: games)
              in _byConsole(listed)) ...[
            _consoleRow(console, games, games.where(ticked.contains).length),
            // ponytail: builds every row of an open console at once; give the
            // dialog slivers if a console with thousands missing opens slowly.
            if (_open.contains(console))
              for (final g in games) _gameRow(g, ticked.contains(g)),
          ],
        ],
      );

  Widget _ruled(
          {double indent = 0, double vertical = 4, required Widget child}) =>
      Container(
        decoration: BoxDecoration(
            border: Border(top: BorderSide(color: context.ui.hairline))),
        padding: EdgeInsets.fromLTRB(indent, vertical, 0, vertical),
        child: child,
      );

  Widget _consoleRow(int console, List<MissingArt> games, int n) {
    final open = _open.contains(console);
    final count = ArtworkStrings.chosen(n, games.length);
    // A narrow screen has no room for the count beside the name.
    final phone = !context.hasSideMenuLayout;
    return _ruled(
      child: Row(
        children: [
          Expanded(
            child: UiCheckRow(
              value: n == 0
                  ? false
                  : n == games.length
                      ? true
                      : null,
              title: _consoleName(console),
              subtitle: phone ? count : null,
              titleStyle: context.ui.body.copyWith(fontWeight: FontWeight.w600),
              onChanged: (on) => _tick(games, on),
            ),
          ),
          if (!phone) ...[
            const SizedBox(width: 12),
            Text(count, style: _muted(context)),
          ],
          const SizedBox(width: 4),
          UiFocusZoom(
            child: IconButton(
              tooltip:
                  open ? ArtworkStrings.hideGames : ArtworkStrings.showGames,
              constraints: BoxConstraints.tightFor(
                  width: context.controlHeight, height: context.controlHeight),
              padding: EdgeInsets.zero,
              alignment: Alignment.centerRight,
              icon: Icon(open ? Icons.expand_less : Icons.expand_more,
                  size: 20, color: context.ui.text),
              onPressed: () => setState(
                  () => open ? _open.remove(console) : _open.add(console)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gameRow(MissingArt game, bool ticked) {
    final phone = !context.hasSideMenuLayout;
    final wanted = _downloads.wanted(game, _choices);
    final cover = game.lacks.containsKey(ArtKind.covers)
        ? CoverStrings.set
        : CoverStrings.title;
    final button = UiButton(
      icon: Icons.image_outlined,
      label: phone ? '' : cover,
      variant: UiButtonVariant.secondary,
      onPressed: () => _setCover(game),
    );
    return _ruled(
      indent: phone ? 16 : 30,
      child: Row(
        children: [
          Expanded(
            child: UiCheckRow(
              value: ticked,
              title: game.title,
              subtitle: [
                ArtworkStrings.lacks([for (final k in wanted) _words[k]!.lack]),
                if (!_isFresh(_downloads, game, _choices))
                  ArtworkStrings.triedBefore,
                if (game.romPaths.length > 1)
                  ArtworkStrings.files(game.romPaths.length),
              ].join(', '),
              onChanged: (on) => _tick([game], on),
            ),
          ),
          const SizedBox(width: 12),
          phone ? Tooltip(message: cover, child: button) : button,
        ],
      ),
    );
  }
}
