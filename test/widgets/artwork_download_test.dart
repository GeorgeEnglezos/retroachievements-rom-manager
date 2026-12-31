import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/artwork_download.dart';
import 'package:rarm/widgets/scan_progress_bar.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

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
  _Downloads(this.games, {super.source, this.result});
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
          covers: 6, notFound: 1, left: 2, stop: LookupStop.limitReached),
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
      (LookupStop.keyRefused, ArtworkStrings.keyRefused),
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
                  stop: stop)));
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
