import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/screenscraper.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/theme/ui_theme.dart';
import 'package:rarm/theme/ui_tokens.dart';
import 'package:rarm/widgets/change_cover_dialog.dart';
import 'package:rarm/widgets/ui/ui_button.dart';

import '../support/fake_screenscraper.dart';

/// A one pixel PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _Downloads extends ArtworkDownloads {
  _Downloads({super.screenScraper}) : super(theGamesDb: TheGamesDb(key: 'k'));

  Map<String, List<FoundCover>> answers = {};
  Map<String, LookupStop> stops = {};
  List<int>? Function(FoundCover) pictures = (_) => _png;
  final searched = <String>[];
  bool chosen = false, full = false;
  (List<String>, String)? saved;
  int resets = 0;

  @override
  Future<({List<FoundCover> covers, Map<String, LookupStop> stops})> findCovers(
    String title,
    int? consoleId,
  ) async {
    searched.add(title);
    return (covers: answers[title] ?? const <FoundCover>[], stops: stops);
  }

  @override
  Future<List<int>?> picture(FoundCover cover) async => pictures(cover);
  @override
  bool hasChosen(String romPath) => chosen;
  @override
  Future<void> setCover(
    List<String> romPaths,
    List<int> picture,
    String extension,
  ) async {
    if (full) throw const FileSystemException('disk full');
    saved = (romPaths, extension);
  }

  @override
  Future<void> resetCover(List<String> romPaths) async => resets++;
}

FoundCover cover(String title, {String? region}) => (
  site: region == null ? TheGamesDb.siteId : ScreenScraper.siteId,
  title: title,
  region: region,
  url: Uri.parse('https://example.com/a'),
  file: '1.jpg',
);

void main() {
  bool? result;
  Future<void> open(
    WidgetTester tester,
    _Downloads d, {
    int? consoleId = 12,
    Future<String?> Function()? pick,
  }) async {
    result = null;
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: uiTheme(UiTokens.standard),
        home: Scaffold(
          body: Builder(
            builder: (context) => UiButton(
              label: 'open',
              onPressed: () async => result = await showChangeCover(
                context,
                title: 'Racer',
                consoleId: consoleId,
                romPaths: ['a', 'b'],
                downloads: d,
                pick: pick ?? () async => null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// Reading and decoding a picture needs real time.
  Future<void> tapAndWait(WidgetTester tester, Finder what) async {
    await tester.runAsync(() async {
      await tester.tap(what);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  bool useOn(WidgetTester t) =>
      t
          .widget<UiButton>(find.widgetWithText(UiButton, CoverStrings.use))
          .onPressed !=
      null;

  testWidgets(
    'searches both sites, again with other words, and uses the pick',
    (tester) async {
      final d = _Downloads(screenScraper: FakeScreenScraper(user: 'Player'))
        ..answers = {
          'Racing': [
            cover('Racer', region: 'us'),
            cover('Gone', region: 'jp'),
            cover('Racer 2'),
          ],
        }
        ..pictures = (c) => c.title == 'Gone' ? null : _png;
      await open(tester, d);
      expect(find.text(CoverStrings.both), findsOneWidget);
      expect(d.searched, isEmpty);
      await tester.tap(find.text(CoverStrings.online));
      await tester.pumpAndSettle();
      expect(d.searched, ['Racer']);
      expect(find.text(CoverStrings.nothing), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Racing');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('ScreenScraper, USA'), findsOneWidget);
      expect(find.text(ArtworkStrings.theGamesDb), findsOneWidget);
      // A cover that can't be fetched is no choice.
      expect(find.text('Gone'), findsNothing);
      expect(useOn(tester), isFalse);

      await tester.tap(find.text('Racer 2'));
      await tester.pump();
      await tapAndWait(tester, find.text(CoverStrings.use));
      expect(d.saved?.$1, ['a', 'b']);
      expect(d.saved?.$2, '.jpg');
      expect(result, isTrue);
      expect(find.text(CoverStrings.changed('Racer')), findsOneWidget);
    },
  );

  testWidgets('says why a site gave nothing, and goes back', (tester) async {
    final d = _Downloads()
      ..stops = {TheGamesDb.siteId: LookupStop.limitReached};
    await open(tester, d);
    expect(find.text(CoverStrings.onlyFrom('TheGamesDB')), findsOneWidget);
    await tester.tap(find.text(CoverStrings.online));
    await tester.pumpAndSettle();
    expect(find.text(CoverStrings.monthUsedUp), findsOneWidget);
    await tester.tap(find.text(CoverStrings.back));
    await tester.pumpAndSettle();
    expect(find.text(CoverStrings.file), findsOneWidget);
    expect(find.text(CoverStrings.monthUsedUp), findsNothing);
  });

  testWidgets('a system no site has can still take a file', (tester) async {
    final d = _Downloads();
    await open(tester, d, consoleId: null);
    expect(find.text(CoverStrings.notCovered), findsOneWidget);
    await tester.tap(find.text(CoverStrings.online));
    await tester.pumpAndSettle();
    expect(d.searched, isEmpty);
  });

  testWidgets('a file: cancelled, no picture, no space, then right', (
    tester,
  ) async {
    final tmp = Directory.systemTemp.createTempSync('change_cover');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final text = File(p.join(tmp.path, 'notes.png'))..writeAsStringSync('hi');
    final good = File(p.join(tmp.path, 'front.PNG'))..writeAsBytesSync(_png);
    final d = _Downloads();
    String? path;
    await open(tester, d, pick: () async => path);
    final file = find.text(CoverStrings.file);
    await tapAndWait(tester, file);
    expect(file, findsOneWidget);

    path = text.path;
    await tapAndWait(tester, file);
    expect(find.text(CoverStrings.badPicture), findsOneWidget);
    expect(d.saved, isNull);

    path = good.path;
    d.full = true;
    await tapAndWait(tester, file);
    expect(find.text(CoverStrings.notSaved), findsOneWidget);

    d.full = false;
    await tapAndWait(tester, file);
    expect(d.saved?.$2, '.PNG');
    expect(result, isTrue);
  });

  testWidgets('back to the original only after a pick', (tester) async {
    final d = _Downloads();
    await open(tester, d);
    expect(find.text(CoverStrings.noneChosen), findsOneWidget);
    await tester.tap(find.text(CoverStrings.original));
    await tester.pumpAndSettle();
    expect(d.resets, 0);

    d.chosen = true;
    await open(tester, d);
    await tester.tap(find.text(CoverStrings.original));
    await tester.pumpAndSettle();
    expect((d.resets, result), (1, true));
  });
}
