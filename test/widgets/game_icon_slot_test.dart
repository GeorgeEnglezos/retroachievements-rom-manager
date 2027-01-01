import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/game_art.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/game_icon_slot.dart';

import '../support/fixtures.dart';

class _Downloads extends ArtworkDownloads {
  final calls = <String>[];

  @override
  Future<void> setIcon(List<String> romPaths, ArtSource picture) async =>
      calls.add('icon ${romPaths.length} ${picture.file ?? picture.raPath}');
  @override
  Future<void> resetIcon(List<String> romPaths) async => calls.add('reset');
  @override
  Future<void> addPicture(
          List<String> romPaths, List<int> picture, String extension) async =>
      calls.add('add $extension');
  @override
  Future<void> removePicture(List<String> romPaths, String file) async =>
      calls.add('remove $file');
}

void main() {
  late _Downloads downloads;
  late int changes;
  setUp(() {
    downloads = _Downloads();
    changes = 0;
  });

  Future<void> show(
    WidgetTester tester,
    Map<String, String> images, {
    double width = 440,
    String? file,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: GameIconSlot(
              rom: RomResult(filePath: 'a.nsp', fileName: 'a.nsp'),
              scraped: ScrapedGame.untitled('a.nsp', images: images),
              romPaths: const ['a.nsp', 'b.nsp'],
              fallback: const Text('none'),
              downloads: downloads,
              pick: (_) async => file,
              onChanged: () => changes++,
            ),
          ),
        ),
      ),
    ),
  );

  final icon = find.byKey(const Key('gameIcon'));
  Finder picture(int n, int of) =>
      find.bySemanticsLabel(IconStrings.picture(n, of));

  testWidgets('a picture dropped on the icon becomes it, elsewhere not', (
    tester,
  ) async {
    await show(tester, {'boxart': 'box.png', 'fanart': 'fan.png'});
    Future<void> drag(Offset to) async {
      final g = await tester.startGesture(
        tester.getCenter(picture(1, 1)),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(find.text(IconStrings.drop), findsOneWidget);
      await g.moveTo(to);
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text(IconStrings.drop), findsNothing);
    }

    await drag(const Offset(600, 500));
    expect(downloads.calls, isEmpty);
    await drag(tester.getCenter(icon));
    expect(downloads.calls, ['icon 2 fan.png']);
    expect(changes, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a phone holds a picture to drag it', (tester) async {
    await show(tester, {'boxart': 'box.png', 'fanart': 'fan.png'});
    expect(find.text(IconStrings.helpTouch), findsOneWidget);
    final g = await tester.startGesture(tester.getCenter(picture(1, 1)));
    await tester.pump(const Duration(milliseconds: 600));
    await g.moveTo(tester.getCenter(icon));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(downloads.calls, ['icon 2 fan.png']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('the menus use, take back and remove', (tester) async {
    await show(tester, {
      'boxart': 'box.png',
      'added_1': 'mine.png',
      'icon': 'box.png',
    });
    Future<void> choose(Finder tile, String item) async {
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await choose(picture(1, 1), IconStrings.use);
    await choose(picture(1, 1), IconStrings.remove);
    await choose(icon, IconStrings.automatic);
    expect(downloads.calls, ['icon 2 mine.png', 'remove mine.png', 'reset']);

    // Nothing to take back or remove here.
    await show(tester, {'boxart': 'box.png', 'fanart': 'fan.png'});
    await tester.tap(icon);
    await tester.pumpAndSettle();
    expect(find.text(IconStrings.view), findsOneWidget);
    expect(find.text(IconStrings.automatic), findsNothing);
    expect(find.text(IconStrings.remove), findsNothing);
  });

  testWidgets('a picture is added from a file, and only a picture', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('icon_slot');
    addTearDown(() => dir.deleteSync(recursive: true));
    final good = File(p.join(dir.path, 'a.png'))..writeAsBytesSync(kTinyPng);
    final bad = File(p.join(dir.path, 'b.png'))..writeAsStringSync('no');
    Future<void> add(String? file) async {
      await show(tester, const {}, file: file);
      await tester.runAsync(() async {
        await tester.tap(find.text(IconStrings.add));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
    }

    await add(null);
    expect(find.text('none'), findsOneWidget);
    expect(downloads.calls, isEmpty);
    await add(good.path);
    expect(downloads.calls, ['add .png']);
    await add(bad.path);
    expect(downloads.calls, hasLength(1));
    expect(find.text(CoverStrings.badPicture), findsOneWidget);
  });

  testWidgets('many pictures fit next to and under the icon', (tester) async {
    for (final width in [328.0, 344.0, 440.0, 700.0]) {
      await show(tester, {
        for (var i = 0; i < 9; i++) 'added_$i': '$i.png',
      }, width: width);
      expect(tester.takeException(), isNull, reason: '$width');
      final first = tester.getRect(picture(1, 8));
      expect(first.left, greaterThan(tester.getRect(icon).right));
      expect(tester.getRect(picture(8, 8)).right, lessThanOrEqualTo(width));
    }
  });
}
