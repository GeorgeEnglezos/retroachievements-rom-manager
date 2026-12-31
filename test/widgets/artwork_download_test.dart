import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/screenscraper.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/artwork_download.dart';
import 'package:rarm/widgets/scan_progress_bar.dart';
import 'package:rarm/widgets/ui/ui_button.dart';
import 'package:rarm/widgets/ui/ui_dialog.dart';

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

  @override
  Future<List<MissingArt>> missing() async => games;
  @override
  Future<void> markOffered(Iterable<MissingArt> games) async =>
      marked = games.toList();
  @override
  Future<DownloadResult> download(List<MissingArt> games) async {
    downloaded = games;
    return result ??
        DownloadResult(covers: games.length, notFound: 0, left: 0);
  }
}

List<MissingArt> games(int consoleId, int n,
        {bool tried = false, bool offered = false}) =>
    [
      for (var i = 0; i < n; i++)
        MissingArt(
            title: 'Racer $i',
            consoleId: consoleId,
            romPaths: ['$consoleId/$i'],
            tried: tried,
            offered: offered),
    ];

/// A site that answers a sign-in with [refusal], or takes it.
class _ScreenScraper extends ScreenScraper {
  _ScreenScraper({String? user, this.left = 19950, super.devId = 'dev'})
      : _name = user,
        super(devPassword: 'pw');
  String? _name;
  int? left;
  LookupStop? refusal;
  bool refused = false;
  int checks = 0;

  @override
  String? get username => _name;
  @override
  bool get signInRefused => refused;
  @override
  bool get ready => available && _name != null && !refused;
  @override
  int? get lookupsLeft => left;
  @override
  Future<void> load() async {}
  @override
  Future<void> checkLimit() async => checks++;
  @override
  Future<LookupStop?> signIn(String name, String password) async {
    if (refusal == null) {
      _name = name;
      refused = false;
    }
    return refusal;
  }

  @override
  Future<void> signOut() async => _name = null;
}

void main() {
  Finder button(String label) => find.widgetWithText(UiButton, label);
  bool enabled(WidgetTester t, String label) =>
      t.widget<UiButton>(button(label)).onPressed != null;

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
          covers: 6, notFound: 1, left: 2, stops: {TheGamesDb.siteId: LookupStop.limitReached}),
    );
    await settings(tester, d);
    expect(find.text('940 lookups left this month.'), findsOneWidget);
    expect(find.text('10 games have no cover'), findsOneWidget);
    expect(find.textContaining('Nintendo Switch, PlayStation 4 and 2 more'),
        findsOneWidget);
    expect(find.textContaining('1 game not found there last time'),
        findsOneWidget);

    await tester.tap(button('Download for 9 games'));
    await tester.pump();
    expect(d.downloaded, hasLength(9));
    expect(
        find.text('Downloaded covers for 6 games. 1 game had no exact match. '
            "This month's lookups are used up, so 2 games will wait."),
        findsOneWidget);
  });

  testWidgets('says why it stopped, without "0 games" before it',
      (tester) async {
    for (final (stop, text) in [
      (LookupStop.keyRefused, ArtworkStrings.keyRefused('TheGamesDB')),
      (null, '${ArtworkStrings.downloaded(0)} ${ArtworkStrings.noMatch(2)}'),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await settings(
          tester,
          _Downloads(games(12, 2),
              source: _Source(),
              result: DownloadResult(
                  covers: 0,
                  notFound: stop == null ? 2 : 0,
                  left: stop == null ? 0 : 2,
                  stops: {TheGamesDb.siteId: ?stop})));
      await tester.tap(button('Download for 2 games'));
      await tester.pump();
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('asks again for games not found before when nothing is new',
      (tester) async {
    final d = _Downloads(games(12, 2, tried: true), source: _Source());
    await settings(tester, d);
    await tester.tap(button('Try again for 2 games'));
    await tester.pump();
    expect(d.downloaded, hasLength(2));
  });

  testWidgets('nothing missing leaves no button', (tester) async {
    await settings(tester, _Downloads([], source: _Source()));
    expect(find.text(ArtworkStrings.allCovered), findsOneWidget);
    expect(find.byType(UiButton), findsNothing);
  });

  testWidgets('no lookups, no key or a running scan greys the button',
      (tester) async {
    await settings(tester, _Downloads(games(12, 2), source: _Source(left: 0)));
    expect(find.text('No lookups left. More in 3 days.'), findsOneWidget);
    expect(enabled(tester, 'Download for 2 games'), isFalse);

    await tester.pumpWidget(const SizedBox());
    await settings(tester, _Downloads(games(12, 2), source: _Source(key: '')));
    expect(find.text(ArtworkStrings.noKey), findsOneWidget);
    expect(enabled(tester, 'Download for 2 games'), isFalse);

    await tester.pumpWidget(const SizedBox());
    await settings(tester, _Downloads(games(12, 2), source: _Source()));
    expect(enabled(tester, 'Download for 2 games'), isTrue);
    final run = ScanRun()..start(total: 3);
    await tester.pump();
    expect(enabled(tester, 'Download for 2 games'), isFalse);
    run.stop();
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Download for 2 games'), isTrue);
  });

  testWidgets('a hidden Settings tab asks the site nothing', (tester) async {
    final source = _Source();
    await settings(tester, _Downloads(games(12, 2), source: source),
        visible: false);
    expect(source.checks, 0);
  });

  testWidgets('the offer downloads the ticked systems and is not repeated',
      (tester) async {
    final d = _Downloads([
      ...games(-1, 3),
      ...games(18, 2),
      ...games(12, 4, tried: true),
      ...games(3, 4, offered: true),
    ], source: _Source());
    await offer(tester, d);
    expect(find.text('5 games have no cover'), findsOneWidget);
    expect(find.text('PlayStation'), findsNothing);

    await tester.tap(find.text('Nintendo DS'));
    await tester.pump();
    await tester.tap(button('Download for 3 games'));
    await tester.pumpAndSettle();
    expect(d.downloaded!.map((g) => g.consoleId).toSet(), {-1});
    expect(d.marked, hasLength(5));
  });

  testWidgets('Not now downloads nothing and is remembered', (tester) async {
    final d = _Downloads(games(-1, 3), source: _Source(left: 2));
    await offer(tester, d);
    expect(find.textContaining(ArtworkStrings.notEnough(2)), findsOneWidget);
    await tester.tap(find.text('Nintendo Switch'));
    await tester.pump();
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

  testWidgets('signing in through the window, a wrong password first',
      (tester) async {
    final site = _ScreenScraper()..refusal = LookupStop.signInRefused;
    final d = _Downloads(games(12, 2), source: _Source(), screenScraper: site);
    await settings(tester, d);
    expect(find.text(ArtworkStrings.needsAccount), findsOneWidget);
    expect(find.text('940 lookups left this month.'), findsOneWidget);

    await tester.tap(button(ArtworkStrings.signIn));
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.signInTitle), findsOneWidget);
    Finder confirm() => find.descendant(
        of: find.byType(UiDialog), matching: button(ArtworkStrings.signIn));
    expect(tester.widget<UiButton>(confirm()).onPressed, isNull);

    final fields = find.byType(TextField);
    await tester.enterText(fields.first, 'Player');
    await tester.enterText(fields.last, 'wrong');
    await tester.pump();
    expect(tester.widget<TextField>(fields.last).obscureText, isTrue);
    await tester.tap(confirm());
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.wrongSignIn), findsOneWidget);

    site.refusal = null;
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.tap(confirm(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(UiDialog), findsNothing);
    expect(find.text('Player, 19,950 lookups left today'), findsOneWidget);
    expect(find.text(ArtworkStrings.usedForRest), findsOneWidget);

    await tester.tap(button(ArtworkStrings.signOut));
    await tester.pumpAndSettle();
    expect(find.text(ArtworkStrings.needsAccount), findsOneWidget);
  });

  testWidgets('ScreenScraper used up, refused, or missing from the build',
      (tester) async {
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(),
            screenScraper: _ScreenScraper(user: 'Player', left: 0)));
    expect(find.text('Player, 0 lookups left today'), findsOneWidget);
    // TheGamesDB does all of it then, so its limit matters again.
    expect(find.text('940 lookups left this month.'), findsOneWidget);
    expect(enabled(tester, 'Download for 2 games'), isTrue);

    await tester.pumpWidget(const SizedBox());
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(),
            screenScraper: _ScreenScraper(user: 'Player')..refused = true));
    expect(find.text(ArtworkStrings.signInAgain), findsOneWidget);
    expect(enabled(tester, ArtworkStrings.signIn), isTrue);

    await tester.pumpWidget(const SizedBox());
    await settings(
        tester,
        _Downloads(games(12, 2),
            source: _Source(), screenScraper: _ScreenScraper(devId: '')));
    expect(find.text(ArtworkStrings.screenScraper), findsNothing);
  });

  testWidgets('signed in, a download needs no TheGamesDB lookups',
      (tester) async {
    final source = _Source(left: 0);
    final d = _Downloads(games(12, 2),
        source: source,
        screenScraper: _ScreenScraper(user: 'Player'),
        result: const DownloadResult(covers: 1, notFound: 0, left: 1, stops: {
          ScreenScraper.siteId: LookupStop.limitReached,
        }));
    await settings(tester, d);
    expect(source.checks, 0);
    // Nobody pulls the sign-in from under a running download.
    final run = ScanRun()..start(total: 3);
    await tester.pump();
    expect(enabled(tester, ArtworkStrings.signOut), isFalse);
    run.stop();
    await tester.pumpAndSettle();

    await tester.tap(button('Download for 2 games'));
    await tester.pump();
    expect(
        find.text('Downloaded covers for 1 game. '
            "Today's ScreenScraper lookups are used up. 1 game will wait."),
        findsOneWidget);
  });

  testWidgets('the offer names both sites once signed in', (tester) async {
    final d = _Downloads(games(-1, 3),
        source: _Source(left: 0), screenScraper: _ScreenScraper(user: 'Player'));
    await offer(tester, d);
    expect(find.text(ArtworkStrings.offerBoth), findsOneWidget);
    await tester.tap(button('Download for 3 games'));
    await tester.pumpAndSettle();
    expect(d.downloaded, hasLength(3));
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
