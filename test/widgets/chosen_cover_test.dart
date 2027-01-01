import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/game_art.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/strings.dart';
import 'package:rarm/widgets/game_detail_dialog.dart';
import 'package:rarm/widgets/ra_image.dart';
import 'package:rarm/widgets/rom_thumb.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A cover picked by hand on a game that has RetroAchievements' own art.
void main() {
  final rom = RomResult(filePath: 'snes/racer.sfc', fileName: 'racer.sfc')
    ..status = RomStatus.supported
    ..gameId = 7
    ..gameTitle = 'Racer'
    ..consoleId = 3
    ..consoleName = 'SNES/Super Famicom'
    ..imageIcon = '/Images/1.png'
    ..imageBoxArt = '/Images/2.png';
  const picked = ScrapedGame.untitled(
    'snes/racer.sfc',
    images: {ScrapedGame.chosen: 'picked.png'},
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    // The image cache wants a folder.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '.dart_tool/none',
        );
  });
  tearDown(() {
    ScrapedStore.instance.clear();
    appModeListenable.value = AppMode.cleaning;
    gameArtListenable.value = GameArt.values;
  });

  Finder file(String path) => find.byWidgetPredicate((w) {
    if (w is! Image) return false;
    final image = w.image;
    return '${image is ResizeImage ? image.imageProvider : image}'.contains(
      path,
    );
  });

  testWidgets('a listing shows it as soon as it is set', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RomThumb(rom: rom, size: 40),
        ),
      ),
    );
    expect(find.byType(RaImage), findsOneWidget);
    ScrapedStore.instance
      ..clear()
      ..seed(picked)
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ..notifyListeners();
    await tester.pump();
    expect(find.byType(RaImage), findsNothing);
    expect(file('picked.png'), findsOneWidget);
  });

  testWidgets('a listing follows the order of pictures at once, and falls back',
      (tester) async {
    ScrapedStore.instance
      ..clear()
      ..seed(const ScrapedGame.untitled('snes/racer.sfc',
          images: {'fanart': 'fan.png'}));
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: RomThumb(rom: rom, size: 40))));
    expect(find.byType(RaImage), findsOneWidget);
    gameArtListenable.value = const [
      GameArt.logo, // It has none.
      GameArt.fanArt,
      GameArt.retroAchievements,
    ];
    await tester.pump();
    expect(file('fan.png'), findsOneWidget);
    expect(find.byType(RaImage), findsNothing);
    // The file is not there, so the next picture takes its place.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(find.byType(RaImage), findsOneWidget);
  });

  for (final (name, size) in [
    ('desktop', const Size(1500, 920)),
    ('phone', const Size(390, 844)),
    ('phone on its side', const Size(844, 390)),
  ]) {
    testWidgets('the game page shows it and offers another, $name', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final change = find.byWidgetPredicate(
        (w) =>
            w is Tooltip && w.message == CoverStrings.title ||
            w is Text && w.data == CoverStrings.title,
      );
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: GameDetailDialog(rom: rom, scraped: picked),
        ),
      );
      await tester.pump();
      expect(file('picked.png'), findsOneWidget);
      expect(change, findsWidgets);
      await tester.ensureVisible(change.first);
      await tester.tap(change.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(CoverStrings.online), findsOneWidget);

      // Kiosk is for playing, not for changing things.
      appModeListenable.value = AppMode.gaming;
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: GameDetailDialog(rom: rom, scraped: picked),
        ),
      );
      await tester.pump();
      expect(change, findsNothing);
    });
  }

  testWidgets('a wide logo is shown whole, a screenshot fills its tile', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GameDetailDialog(
          rom: RomResult(filePath: 'switch/racer.nsp', fileName: 'racer.nsp'),
          scraped: const ScrapedGame.untitled(
            'switch/racer.nsp',
            images: {'marquee': 'logo.png', 'screenshot': 'shot.png'},
          ),
        ),
      ),
    );
    await tester.pump();
    BoxFit? fit(String path) => tester.widget<Image>(file(path)).fit;
    expect(fit('logo.png'), BoxFit.contain);
    expect(fit('shot.png'), BoxFit.cover);
  });
}
