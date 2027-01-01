import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/services/scraper/art_choices.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/services/scraper/screenscraper.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/artwork_download.dart';
import 'package:rarm/widgets/scan_progress_bar.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:rarm/widgets/ui/ui_check_row.dart';
import 'package:rarm/widgets/ui/ui_dialog.dart';
import 'package:rarm/widgets/ui/ui_dropdown.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_screenscraper.dart';

class _Source extends TheGamesDb {
  _Source({super.key = 'key', this.left = 940});
  final int left;
  int checks = 0;

  @override
  Future<void> checkLimit() async {
    checks++;
    lookupsLeft = left;
    renewsIn = const Duration(days: 3);
  }
}

class _Downloads extends ArtworkDownloads {
  _Downloads(this.games, {TheGamesDb? source, super.screenScraper, this.result})
      : super(theGamesDb: source);
  final List<MissingArt> games;
  final DownloadResult? result;
  List<MissingArt>? downloaded;
  List<MissingArt>? marked;
  ArtChoices? choices;

  /// The games given a cover by hand; they stop being missing.
  final reset = <String>[];
  @override
  bool hasChosen(String romPath) => true;
  @override
  Future<void> resetCover(List<String> romPaths) async {
    reset.addAll(romPaths);
    games.removeWhere((g) => g.romPaths.any(romPaths.contains));
    // As the real one does by saving.
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    ScrapedStore.instance.notifyListeners();
  }

  @override
  Future<List<MissingArt>> missing() async => games;
  @override
  Future<void> markOffered(Iterable<MissingArt> games) async =>
      marked = games.toList();
  @override
  Future<DownloadResult> download(List<MissingArt> games,
      [ArtChoices choices = const ArtChoices()]) async {
    downloaded = games;
    this.choices = choices;
    return result ??
        DownloadResult(
            got: {for (final k in choices.kinds) k: games.length},
            notFound: 0,
            left: 0);
  }
}

const _all = {ScreenScraper.siteId, TheGamesDb.siteId};

List<MissingArt> games(int consoleId, int n,
        {bool tried = false,
        bool offered = false,
        Set<ArtKind> lacks = const {ArtKind.covers, ArtKind.details}}) =>
    [
      for (var i = 0; i < n; i++)
        MissingArt(
            title: 'Racer $i',
            consoleId: consoleId,
            romPaths: ['$consoleId/$i'],
            lacks: {for (final k in lacks) k: tried ? _all : const {}},
            offered: offered),
    ];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Room for the whole window; the default is a phone on its side.
    final view = TestWidgetsFlutterBinding.ensureInitialized()
        .platformDispatcher
        .views
        .first;
    view.physicalSize = const Size(1200, 1000);
    view.devicePixelRatio = 1;
    addTearDown(view.reset);
  });

  Finder button(String label) => find.widgetWithText(UiButton, label);
  bool enabled(WidgetTester t, String label) =>
      t.widget<UiButton>(button(label)).onPressed != null;

  // Icon only on this narrow a screen, or with its words.
  final sets = find.byWidgetPredicate((w) =>
      w is UiButton && w.icon == Icons.image_outlined);
  Finder row(String title) => find.widgetWithText(UiCheckRow, title);

  Future<void> settings(WidgetTester tester, _Downloads d,
      {bool visible = true}) async {
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Scaffold(
        body: IndexedStack(index: visible ? 0 : 1, children: [
          ArtworkDownloadSection(downloads: d),
          const SizedBox(),
        ]),
      ),
    ));
    await tester.pumpAndSettle();
  }

  const gamesDb = 'Download from TheGamesDB';
  const both = ArtworkStrings.downloadBoth;

  /// Presses the card's button [label] and the one in the window it opens.
  Future<void> downloadFrom(WidgetTester tester, String label, int n) async {
    await tester.tap(button(label));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(UiDialog),
        matching: button(ArtworkStrings.downloadFor(n))));
    await tester.pumpAndSettle();
  }

  Future<void> offer(WidgetTester tester, _Downloads d) async {
    await tester.pumpWidget(MaterialApp(
      theme: uiTheme(UiTokens.standard),
      home: Scaffold(
        body: Builder(
          builder: (context) => UiButton(
            label: 'open',
            onPressed: () => offerArtworkDownload(context, downloads: d),
          ),
        ),
      ),
    ));
    await tester.tap(button('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Settings counts the games and downloads only the new ones',
      (tester) async {
    final d = _Downloads(
      [...games(-4, 3), ...games(-1, 5), ...games(-9, 1), ...games(12, 1, tried: true)],
      source: _Source(),
      result: const DownloadResult(
          got: {ArtKind.covers: 6, ArtKind.details: 1, ArtKind.fanArt: 2},
          notFound: 1, left: 2, stops: {TheGamesDb.siteId: LookupStop.limitReached}),
    );
    await settings(tester, d);
    expect(find.text('No sign-in needed. 940 lookups left this month.'), findsOneWidget);
    // Each kind on its own, and nothing for what no game misses.
    expect(find.text('Covers'), findsOneWidget);
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('10'), findsNWidgets(2));
    expect(find.text('Logos'), findsNothing);

    await downloadFrom(tester, gamesDb, 9);
    expect(d.downloaded, hasLength(9));
    expect(
        find.text('Downloaded 6 covers, details for 1 game and fan art for '
            '2 games. Found nothing for 1 game. '
            "This month's lookups are used up, so 2 games will wait."),
        findsOneWidget);
  });

  testWidgets('says why it stopped, without "0 games" before it',
      (tester) async {
    for (final (stop, text) in [
      (LookupStop.keyRefused, ArtworkStrings.keyRefused('TheGamesDB')),
      (null, ArtworkStrings.foundNothing(2)),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await settings(
          tester,
          _Downloads(games(12, 2),
              source: _Source(),
              result: DownloadResult(
                  got: const {},
                  notFound: stop == null ? 2 : 0,
                  left: stop == null ? 0 : 2,
                  stops: {TheGamesDb.siteId: ?stop})));
      await downloadFrom(tester, gamesDb, 2);
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('asks again for games not found before when nothing is new',
      (tester) async {
    final d = _Downloads(games(12, 2, tried: true), source: _Source());
    await settings(tester, d);
    await downloadFrom(tester, gamesDb, 2);
    expect(d.downloaded, hasLength(2));
  });

  testWidgets('nothing missing leaves no button', (tester) async {
    await settings(tester, _Downloads([], source: _Source()));
    expect(find.text(ArtworkStrings.allCovered), findsOneWidget);
    expect(find.byType(UiButton), findsNothing);
  });

  testWidgets('no lookups or key leaves only the list, a running scan nothing',
      (tester) async {
    await settings(tester, _Downloads(games(12, 2), source: _Source(left: 0)));
    expect(find.text('No lookups left. More in 3 days.'), findsOneWidget);
    // The list still opens, to set covers by hand.
    await tester.tap(button('Show 2 games'));
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.chooseGames), findsOneWidget);
    expect(sets, findsNWidgets(2));

    await tester.pumpWidget(const SizedBox());
    await settings(tester, _Downloads(games(12, 2), source: _Source(key: '')));
    expect(find.text(ArtworkStrings.noKey), findsOneWidget);
    expect(button('Show 2 games'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await settings(tester, _Downloads(games(12, 2), source: _Source()));
    expect(enabled(tester, gamesDb), isTrue);
    final run = ScanRun()..start(total: 3);
    await tester.pump();
    expect(enabled(tester, gamesDb), isFalse);
    run.stop();
    await tester.pumpAndSettle();
    expect(enabled(tester, gamesDb), isTrue);
  });

  testWidgets('a hidden Settings tab asks the site nothing', (tester) async {
    final source = _Source();
    await settings(tester, _Downloads(games(12, 2), source: source),
        visible: false);
    expect(source.checks, 0);
  });

  Future<void> chooseGames(WidgetTester tester) async {
    await tester.tap(button(ArtworkStrings.chooseGames));
    await tester.pumpAndSettle();
  }

  Future<void> done(WidgetTester tester) async {
    await tester.tap(button(ArtworkStrings.done));
    await tester.pumpAndSettle();
  }

  testWidgets('the offer downloads the ticked systems and is not repeated',
      (tester) async {
    final d = _Downloads([
      ...games(-1, 3),
      ...games(18, 2),
      ...games(12, 4, tried: true),
      ...games(3, 4, offered: true),
    ], source: _Source());
    await offer(tester, d);
    expect(find.text('5 of 5 games'), findsOneWidget);
    await chooseGames(tester);
    expect(find.text('PlayStation'), findsNothing);

    await tester.tap(find.text('Nintendo DS'));
    await tester.pump();
    await done(tester);
    expect(find.text('3 of 5 games'), findsOneWidget);
    await tester.tap(button('Download for 3 games'));
    await tester.pumpAndSettle();
    expect(d.downloaded!.map((g) => g.consoleId).toSet(), {-1});
    expect(d.marked, hasLength(5));
  });

  testWidgets('Not now downloads nothing and is remembered', (tester) async {
    final d = _Downloads(games(-1, 3), source: _Source(left: 2));
    await offer(tester, d);
    expect(find.textContaining(ArtworkStrings.notEnough(2)), findsOneWidget);
    await chooseGames(tester);
    await tester.tap(find.text('Nintendo Switch'));
    await tester.pump();
    await done(tester);
    expect(enabled(tester, 'Download'), isFalse);
    await tester.tap(button(ArtworkStrings.notNow));
    await tester.pumpAndSettle();
    expect(d.downloaded, isNull);
    expect(d.marked, hasLength(3));
  });

  testWidgets('no offer without new games, a key or lookups', (tester) async {
    for (final d in [
      _Downloads(games(-1, 3, offered: true), source: _Source()),
      _Downloads(games(-1, 3), source: _Source(key: '')),
      _Downloads(games(-1, 3), source: _Source(left: 0)),
    ]) {
      await offer(tester, d);
      expect(find.text(ArtworkStrings.notNow), findsNothing);
      expect(d.marked, isNull);
    }
  });

  testWidgets('the choice window can leave a console out, or be closed',
      (tester) async {
    final d = _Downloads([...games(12, 2), ...games(-1, 1)], source: _Source());
    await settings(tester, d);
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    await tester.tap(button(ArtworkStrings.notNow));
    await tester.pumpAndSettle();
    expect(d.downloaded, isNull);

    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    await chooseGames(tester);
    await tester.tap(find.text('Nintendo Switch').last);
    await tester.pump();
    await done(tester);
    await tester.tap(button('Download for 2 games'));
    await tester.pumpAndSettle();
    expect(d.downloaded!.map((g) => g.consoleId).toSet(), {12});
  });

  testWidgets('the checklist ticks single games and says what each lacks',
      (tester) async {
    final d = _Downloads([
      ...games(12, 2),
      const MissingArt(title: 'Bare', consoleId: 12, romPaths: [
        'b'
      ], lacks: {ArtKind.covers: _all, ArtKind.details: _all}),
      const MissingArt(title: 'Known', consoleId: 12, romPaths: ['k']),
      const MissingArt(
          title: 'Plain', consoleId: 12, romPaths: ['p'], lacks: {ArtKind.fanArt: {}}),
      ...games(-1, 1),
    ], source: _Source());
    await settings(tester, d);
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    expect(find.text('5 games miss one'), findsOneWidget);
    expect(find.text('4 games miss them'), findsOneWidget);
    expect(find.text('1 game misses it'), findsOneWidget);
    // TheGamesDB has no 3D boxes or cartridges, so those rows are not there.
    expect(find.text('No game misses one'), findsNWidgets(3));
    expect(row(ArtworkStrings.media), findsNothing);
    expect(find.textContaining('The other one had nothing last time.'),
        findsOneWidget);
    // What was not found last time starts out unticked.
    expect(find.textContaining('4 of 5 games'), findsOneWidget);

    await chooseGames(tester);
    expect(find.text('3 of 4 games'), findsOneWidget);
    expect(tester.widget<UiCheckRow>(row('PlayStation')).value, isNull);
    expect(find.text('No cover, no details, not found last time'),
        findsOneWidget);
    expect(find.text('No cover'), findsOneWidget);
    expect(find.text('Plain'), findsNothing);
    // Only the first console starts open.
    expect(sets, findsNWidgets(4));
    await tester.tap(find.byTooltip(ArtworkStrings.showGames));
    await tester.pump();
    expect(sets, findsNWidgets(5));
    await tester.tap(find.text('Bare'));
    await tester.tap(find.text('Known'));
    await tester.pump();
    await done(tester);

    // Another kind adds its games, and keeps what was ticked by hand.
    await tester.tap(row(ArtworkStrings.fanArt));
    await tester.pump();
    expect(find.textContaining('5 of 6 games'), findsOneWidget);
    await chooseGames(tester);
    expect(find.text('No fan art'), findsOneWidget);
    // It has a cover already, which can be changed.
    expect(sets, findsNWidgets(6));
    expect(button(CoverStrings.title), findsOneWidget);
    await done(tester);
    await tester.tap(button('Download for 5 games').last);
    await tester.pumpAndSettle();
    expect(d.downloaded!.map((g) => g.title),
        unorderedEquals(['Racer 0', 'Racer 1', 'Bare', 'Plain', 'Racer 0']));
    expect(d.choices!.kinds, {ArtKind.covers, ArtKind.details, ArtKind.fanArt});
  });

  testWidgets('each kind has its own site, remembered for next time',
      (tester) async {
    _Downloads make() => _Downloads(games(12, 2),
        source: _Source(), screenScraper: FakeScreenScraper(user: 'Player'));
    await settings(tester, make());
    await tester.tap(button(both));
    await tester.pumpAndSettle();
    expect(find.text('ScreenScraper first'), findsNWidgets(6));
    // The other site has none of these.
    expect(find.text('ScreenScraper only'), findsNWidgets(2));
    final sites = find.byType(UiDropdown<SitePick>).at(1);
    await tester.tap(sites);
    await tester.pumpAndSettle();
    // The list is as wide as its button and right under it.
    final list = tester.getRect(find.byType(PopupMenuItem<SitePick>).first);
    final under = tester.getRect(sites);
    expect((list.left, list.right), (under.left, under.right));
    await tester.tap(find.text('TheGamesDB only').last);
    await tester.pumpAndSettle();
    expect(find.text('TheGamesDB only'), findsOneWidget);
    // Kept even without a download.
    await tester.tap(button(ArtworkStrings.notNow));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    final d = make();
    await settings(tester, d);
    await downloadFrom(tester, both, 2);
    expect(d.choices!.pick(ArtKind.details), (site: TheGamesDb.siteId, only: true));
    expect(d.choices!.pick(ArtKind.covers),
        (site: ScreenScraper.siteId, only: false));
  });

  testWidgets('a site\'s own button downloads from that site only',
      (tester) async {
    await const ArtChoices()
        .withPick(ArtKind.covers, (site: ScreenScraper.siteId, only: true))
        .tick(ArtKind.media, true)
        .save();
    final d = _Downloads([
      ...games(12, 2),
      // Only ScreenScraper has these.
      ...games(12, 1, lacks: {ArtKind.media}),
    ], source: _Source(), screenScraper: FakeScreenScraper(user: 'Player'));
    await settings(tester, d);
    await downloadFrom(tester, gamesDb, 2);
    for (final k in [ArtKind.covers, ArtKind.media]) {
      expect(d.choices!.order(k, [d.screenScraper, d.theGamesDb]).map((s) => s.id),
          k == ArtKind.covers ? [TheGamesDb.siteId] : isEmpty);
    }
    // The pick for both sites is as it was.
    final saved = await ArtChoices.load();
    expect(saved.pick(ArtKind.covers).site, ScreenScraper.siteId);
    expect(saved.from, isNull);
  });

  testWidgets('everything fits across a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(),
            screenScraper: FakeScreenScraper(user: 'Player')));
    await tester.tap(button(both));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final list = button(ArtworkStrings.chooseGames);
    await tester.ensureVisible(list);
    await tester.pumpAndSettle();
    expect(tester.getRect(list).right,
        lessThan(tester.getRect(find.byType(UiDialog)).right));
  });

  testWidgets('signed out there is one site, and the pick is not lost',
      (tester) async {
    await const ArtChoices()
        .withPick(ArtKind.covers, (site: ScreenScraper.siteId, only: true))
        .save();
    final d = _Downloads(games(12, 2),
        source: _Source(), screenScraper: FakeScreenScraper());
    await settings(tester, d);
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    expect(find.byType(UiDropdown<SitePick>), findsNothing);
    await tester.tap(button('Download for 2 games').last);
    await tester.pumpAndSettle();
    expect(d.downloaded, hasLength(2));
    expect((await ArtChoices.load()).pick(ArtKind.covers).only, isTrue);
  });

  testWidgets('a used up site that is the only one greys Download',
      (tester) async {
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(),
            screenScraper: FakeScreenScraper(user: 'Player', left: 0)));
    expect(enabled(tester, 'Download from ScreenScraper'), isFalse);
    expect(enabled(tester, gamesDb), isTrue);
    expect(button(both), findsNothing);
  });

  testWidgets('a second lookup per game counts against what is left',
      (tester) async {
    await settings(
        tester,
        _Downloads(games(12, 2, lacks: {...ArtKind.values}),
            source: _Source(left: 3)));
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    expect(find.textContaining(ArtworkStrings.notEnough(3)), findsNothing);
    await tester.tap(row(ArtworkStrings.logos));
    await tester.pump();
    expect(find.textContaining(ArtworkStrings.notEnough(3)), findsOneWidget);
  });

  testWidgets('a game given a cover leaves the list, the last one closes it',
      (tester) async {
    final d = _Downloads(games(12, 2, lacks: {ArtKind.covers}), source: _Source());
    await settings(tester, d);
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    await chooseGames(tester);
    Future<void> change() async {
      await tester.tap(sets.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(CoverStrings.original));
      await tester.pumpAndSettle();
    }

    await change();
    expect(sets, findsOneWidget);
    await change();
    expect(d.reset, hasLength(2));
    expect(find.byType(UiDialog), findsNothing);
    // The card behind it counts again, though nothing was downloaded.
    expect(d.downloaded, isNull);
    expect(button(gamesDb), findsNothing);
  });

  testWidgets('a game that still lacks something stays after a cover',
      (tester) async {
    await settings(tester, _Downloads(games(12, 1), source: _Source()));
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    await chooseGames(tester);
    await tester.tap(sets);
    await tester.pumpAndSettle();
    await tester.tap(find.text(CoverStrings.original));
    await tester.pumpAndSettle();
    expect(find.text('No details'), findsOneWidget);
    expect(button(CoverStrings.title), findsOneWidget);
  });

  testWidgets('nothing ticked greys Download; other kinds stay in reach',
      (tester) async {
    await settings(tester,
        _Downloads(games(12, 2, lacks: {ArtKind.logos}), source: _Source()));
    expect(find.text('Logos'), findsOneWidget);
    await tester.tap(button(gamesDb));
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Download'), isFalse);
    expect(tester.widget<UiButton>(button(ArtworkStrings.chooseGames)).onPressed,
        isNull);
    await tester.tap(row(ArtworkStrings.logos));
    await tester.pump();
    await tester.tap(button('Download for 2 games'));
    await tester.pumpAndSettle();
    expect(find.text('Downloaded 2 covers, details for 2 games and 2 logos.'),
        findsOneWidget);
  });

  testWidgets('ScreenScraper used up, refused, or missing from the build',
      (tester) async {
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(),
            screenScraper: FakeScreenScraper(user: 'Player', left: 0)));
    expect(find.text('Connected. 0 lookups left today.'), findsOneWidget);
    // TheGamesDB does all of it then, so its limit matters again.
    expect(find.text('No sign-in needed. 940 lookups left this month.'), findsOneWidget);
    expect(enabled(tester, gamesDb), isTrue);

    await tester.pumpWidget(const SizedBox());
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(),
            screenScraper: FakeScreenScraper(user: 'Player')..refused = true));
    expect(find.text(ArtworkStrings.refusedHere), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(), screenScraper: FakeScreenScraper(devId: '')));
    expect(find.text(ArtworkStrings.screenScraper), findsNothing);
  });

  testWidgets('signed in, a download needs no TheGamesDB lookups',
      (tester) async {
    final source = _Source(left: 0);
    final d = _Downloads(games(12, 2),
        source: source,
        screenScraper: FakeScreenScraper(user: 'Player'),
        result: const DownloadResult(
            got: {ArtKind.covers: 1}, notFound: 0, left: 1, stops: {
          ScreenScraper.siteId: LookupStop.limitReached,
        }));
    await settings(tester, d);
    expect(find.text('Connected. 19,950 lookups left today.'), findsOneWidget);
    expect(find.text('No lookups left. More in 3 days.'), findsOneWidget);
    expect(enabled(tester, gamesDb), isFalse);

    await downloadFrom(tester, 'Download from ScreenScraper', 2);
    expect(
        find.text('Downloaded 1 cover. '
            "Today's ScreenScraper lookups are used up. 1 game will wait."),
        findsOneWidget);
  });

  testWidgets('the phone bar names the download and offers Stop',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final run = ScanRun()
      ..start(total: 99, title: ArtworkStrings.downloading)
      ..tick();
    addTearDown(run.stop);
    await tester.pumpWidget(MaterialApp(
        theme: uiTheme(UiTokens.standard),
        home: const Scaffold(body: ScanProgressBar())));
    expect(find.text('Downloading artwork, 1 of 99'), findsOneWidget);
    await tester.tap(find.text(ShellStrings.stop));
    await tester.pump();
    expect(find.text(ShellStrings.stopping), findsOneWidget);
    expect(run.cancelled, isTrue);
    expect(ScanProgress.instance.running, isTrue);
  });
}
