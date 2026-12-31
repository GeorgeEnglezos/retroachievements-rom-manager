import 'package:material_ui/material_ui.dart';

import '../services/console_map.dart';
import '../services/library.dart';
import '../services/scan_progress.dart';
import '../services/scan_run.dart';
import '../services/scraper/artwork_download.dart';
import '../services/scraper/artwork_site.dart';
import '../services/scraper/scraped_store.dart';
import '../services/scraper/screenscraper.dart';
import '../services/scraper/thegamesdb.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'screenscraper_sign_in.dart';
import 'ui/ui_button.dart';
import 'ui/ui_check_row.dart';
import 'ui/ui_dialog.dart';

TextStyle _muted(BuildContext context) => context.ui.body
    .copyWith(fontSize: 13, height: 18 / 13, color: context.ui.muted);

/// Console id -> its games, the console with the most first.
List<MapEntry<int, List<MissingArt>>> _byConsole(Iterable<MissingArt> games) {
  final out = <int, List<MissingArt>>{};
  for (final g in games) {
    out.putIfAbsent(g.consoleId, () => []).add(g);
  }
  return out.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
}

String _consoleName(int id) => ConsoleMap.nameFor(id) ?? '';

/// Downloads [games] and says how it went, wherever the user is by then.
Future<void> _download(BuildContext context, ArtworkDownloads downloads,
    List<MissingArt> games) async {
  if (ScanRun.busy) return;
  final messenger = ScaffoldMessenger.of(context);
  final result = await downloads.download(games);
  messenger.showSnackBar(SnackBar(
    content: Text(_summary(result)),
    duration: const Duration(seconds: 8),
  ));
}

String _summary(DownloadResult r) => [
      // Before a reason for stopping, "0 games" is only noise.
      if (r.covers > 0 || r.stops.isEmpty) ArtworkStrings.downloaded(r.covers),
      if (r.notFound > 0) ArtworkStrings.noMatch(r.notFound),
      if (r.stops[ScreenScraper.siteId] case final stop?)
        _reason(stop, ArtworkStrings.screenScraper, ArtworkStrings.dayUsedUp),
      if (r.stops[TheGamesDb.siteId] case final stop?)
        _reason(stop, ArtworkStrings.theGamesDb,
            ArtworkStrings.limitReached(r.left))
      else if (r.left > 0)
        r.stops.isEmpty
            ? ArtworkStrings.stopped(r.left)
            : ArtworkStrings.willWait(r.left),
    ].join(' ');

String _reason(LookupStop stop, String site, String limit) => switch (stop) {
      LookupStop.limitReached => limit,
      LookupStop.keyRefused => ArtworkStrings.keyRefused(site),
      LookupStop.signInRefused => ArtworkStrings.signInRefused,
      LookupStop.unreachable => ArtworkStrings.unreachable(site),
    };

/// How many TheGamesDB lookups are left, in words, once it has said.
String? _lookups(TheGamesDb source) => source.key.isEmpty
    ? ArtworkStrings.noKey
    : source.lookupsLeft == null
        ? null
        : ArtworkStrings.lookupsLeft(source.lookupsLeft!, source.renewsIn);

/// Settings, under Artwork import: how many games have no cover, and the
/// button that downloads them.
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
  ]);

  /// Null until counted.
  List<MissingArt>? _missing;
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
    var missing = await _downloads.missing();
    final ready = site.ready;
    if (missing.isNotEmpty) await _downloads.checkLimits();
    // Without ScreenScraper, other games count as not found before.
    if (site.ready != ready) missing = await _downloads.missing();
    _counting = false;
    if (!mounted) return;
    setState(() => _missing = missing);
    await _count();
  }

  Future<void> _signIn() async {
    if (await showScreenScraperSignIn(context, _downloads.screenScraper)) {
      _changed();
    }
  }

  Future<void> _signOut() async {
    await _downloads.screenScraper.signOut();
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final missing = _missing;
    final fresh = [
      for (final g in missing ?? const <MissingArt>[])
        if (!g.tried) g,
    ];
    final tried = (missing?.length ?? 0) - fresh.length;
    // With nothing new to look for, the button asks again for the rest.
    final again = fresh.isEmpty && tried > 0;
    final games = again ? missing! : fresh;
    final theGamesDb = _downloads.theGamesDb;
    final screenScraper = _downloads.screenScraper;
    final user = screenScraper.username;
    final ready =
        games.isNotEmpty && _downloads.canDownload && !ScanRun.busy;
    final rule = BoxDecoration(border: Border(top: BorderSide(color: ui.hairline)));
    Widget row(String title, String? subtitle, {Widget? button}) => Container(
          decoration: rule,
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: ui.body.copyWith(fontWeight: FontWeight.w600)),
                    if (subtitle != null)
                      Text(subtitle, style: _muted(context)),
                  ],
                ),
              ),
              if (button != null) ...[const SizedBox(width: 12), button],
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (screenScraper.available)
          row(
            ArtworkStrings.screenScraper,
            user == null
                ? ArtworkStrings.needsAccount
                : screenScraper.signInRefused
                    ? ArtworkStrings.signInAgain
                    : ArtworkStrings.signedInAs(
                        user, screenScraper.lookupsLeft),
            button: UiButton(
              label: screenScraper.ready
                  ? ArtworkStrings.signOut
                  : ArtworkStrings.signIn,
              variant: UiButtonVariant.secondary,
              // A running download is using the sign-in.
              onPressed: ScanRun.busy
                  ? null
                  : screenScraper.ready
                      ? _signOut
                      : _signIn,
            ),
          ),
        row(
          ArtworkStrings.theGamesDb,
          screenScraper.canAsk && theGamesDb.ready
              ? ArtworkStrings.usedForRest
              : _lookups(theGamesDb) ?? ArtworkStrings.siteAbout,
        ),
        if (missing != null)
          row(
            missing.isEmpty
                ? ArtworkStrings.allCovered
                : ArtworkStrings.noCover(missing.length),
            missing.isEmpty
                ? null
                : [
                    ArtworkStrings.consoles([
                      for (final e in _byConsole(missing)) _consoleName(e.key),
                    ]),
                    if (tried > 0) ArtworkStrings.notFoundBefore(tried),
                  ].join('\n'),
          ),
        if (games.isNotEmpty) ...[
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: UiButton(
              icon: again ? Icons.refresh : Icons.download_outlined,
              label: again
                  ? ArtworkStrings.tryAgain(games.length)
                  : ArtworkStrings.downloadFor(games.length),
              variant:
                  again ? UiButtonVariant.secondary : UiButtonVariant.primary,
              onPressed:
                  ready ? () => _download(context, _downloads, games) : null,
            ),
          ),
        ],
      ],
    );
  }
}

/// Offers after a scan to download covers for the games that have none and
/// were not offered before. Says nothing when there are none, or nothing can be
/// downloaded now.
Future<void> offerArtworkDownload(BuildContext context,
    {ArtworkDownloads? downloads}) async {
  downloads ??= ArtworkDownloads.instance;
  final games = [
    for (final g in await downloads.missing())
      if (!g.tried && !g.offered) g,
  ];
  if (games.isEmpty) return;
  await downloads.checkLimits();
  if (!downloads.canDownload || !context.mounted) return;
  final chosen = await showDialog<List<MissingArt>>(
    context: context,
    builder: (_) => _OfferDialog(games: games, downloads: downloads!),
  );
  await downloads.markOffered(games);
  if (chosen != null && context.mounted) {
    await _download(context, downloads, chosen);
  }
}

class _OfferDialog extends StatefulWidget {
  final List<MissingArt> games;
  final ArtworkDownloads downloads;
  const _OfferDialog({required this.games, required this.downloads});

  @override
  State<_OfferDialog> createState() => _OfferDialogState();
}

class _OfferDialogState extends State<_OfferDialog> {
  late final _systems = _byConsole(widget.games);
  final _unticked = <int>{};

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final chosen = [
      for (final s in _systems)
        if (!_unticked.contains(s.key)) ...s.value,
    ];
    final both = widget.downloads.screenScraper.canAsk;
    final theGamesDb = widget.downloads.theGamesDb;
    final left = theGamesDb.lookupsLeft;
    return UiDialog(
      title: ArtworkStrings.noCover(widget.games.length),
      actions: [
        UiButton(
          label: ArtworkStrings.notNow,
          variant: UiButtonVariant.secondary,
          onPressed: () => Navigator.pop(context),
        ),
        UiButton(
          label: ArtworkStrings.downloadFor(chosen.length),
          onPressed:
              chosen.isEmpty ? null : () => Navigator.pop(context, chosen),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            [
              both ? ArtworkStrings.offerBoth : ArtworkStrings.offer,
              // ScreenScraper has thousands a day.
              if (!both)
                ?left != null && left < chosen.length
                    ? ArtworkStrings.notEnough(left)
                    : _lookups(theGamesDb),
            ].join(' '),
            style: _muted(context),
          ),
          const SizedBox(height: 12),
          for (final s in _systems)
            Container(
              decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: ui.hairline))),
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: UiCheckRow(
                      value: !_unticked.contains(s.key),
                      title: _consoleName(s.key),
                      onChanged: (on) => setState(() =>
                          on ? _unticked.remove(s.key) : _unticked.add(s.key)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(ArtworkStrings.games(s.value.length),
                      style: _muted(context)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
