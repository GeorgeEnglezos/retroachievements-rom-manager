import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/folder_stats.dart';
import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/widgets/library_tiles.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(
          width: SystemCard.maxWidth,
          height: SystemCard.height,
          child: child,
        ),),
    ),
  );

  Future<void> hover(WidgetTester tester, Finder f) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(f));
    await tester.pump();
  }

  final scanned = FolderStats(
    path: 'x',
    totalGames: 219,
    totalSizeBytes: 3 << 30,
    gamesScanned: 219,
    gamesWithAchievements: 202,
    lastScanned: DateTime(2026),
  );

  testWidgets('a scanned system shows folder, size and the bar count', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SystemCard(
          name: 'gba',
          displayName: 'Pocket Advance',
          stats: scanned,
          consoleId: 5,
          onTap: () {},
        ),
      ),
    );
    expect(find.text('Pocket Advance'), findsOneWidget);
    expect(find.text('gba, 3.0 GB'), findsOneWidget);
    expect(find.text('202/219'), findsOneWidget);
  });

  testWidgets('Kiosk shows only the name, logo and bar unless told otherwise', (
    tester,
  ) async {
    appModeListenable.value = AppMode.gaming;
    addTearDown(() {
      appModeListenable.value = AppMode.cleaning;
      playViewListenable.value = const PlayView();
    });
    for (final row in [false, true]) {
      for (final details in [false, true]) {
        playViewListenable.value = PlayView(folderDetails: details);
        await tester.pumpWidget(
          host(
            row
                ? SystemRow(
                    key: UniqueKey(),
                    name: 'gba',
                    displayName: 'Pocket Advance',
                    stats: scanned,
                    consoleId: 5,
                    onTap: () {},
                  )
                : SystemCard(
                    key: UniqueKey(),
                    name: 'gba',
                    displayName: 'Pocket Advance',
                    stats: scanned,
                    consoleId: 5,
                    onTap: () {},
                  ),
          ),
        );
        final shown = details ? findsOneWidget : findsNothing;
        expect(find.textContaining('gba'), shown);
        expect(find.textContaining('3.0 GB'), shown);
        expect(find.text('Pocket Advance'), findsOneWidget);
        expect(find.text('202/219'), findsOneWidget);
      }
    }
  });

  testWidgets('a system RA does not cover says there is nothing to earn', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SystemCard(
          name: 'switch',
          displayName: 'switch',
          stats: FolderStats(
            path: 'x',
            totalGames: 53,
            totalSizeBytes: 1 << 30,
          ),
          consoleId: null,
          onTap: () {},
        ),
      ),
    );
    expect(find.text('switch, 53 games, 1.0 GB'), findsOneWidget);
    expect(find.text('No achievements to earn'), findsOneWidget);
  });

  testWidgets('an unscanned supported system says so instead of a bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SystemCard(
          name: 'gba',
          displayName: 'Pocket Advance',
          stats: FolderStats(path: 'x', totalGames: 3),
          consoleId: 5,
          onTap: () {},
        ),
      ),
    );
    expect(find.text('Not scanned yet'), findsOneWidget);
  });

  testWidgets('a favorite wears the heart', (tester) async {
    await tester.pumpWidget(
      host(
        SystemCard(
          name: 'gba',
          displayName: 'Pocket Advance',
          stats: scanned,
          consoleId: 5,
          favorite: true,
          onTap: () {},
        ),
      ),
    );
    expect(find.byIcon(Icons.favorite), findsOneWidget);
  });

  testWidgets('the "..." menu shows on hover and opens the menu', (
    tester,
  ) async {
    Offset? opened;
    await tester.pumpWidget(
      host(
        SystemCard(
          name: 'gba',
          displayName: 'Pocket Advance',
          stats: scanned,
          consoleId: 5,
          onTap: () {},
          onMenu: (at) => opened = at,
        ),
      ),
    );
    expect(find.byType(CardMenuButton), findsNothing);
    await hover(tester, find.byType(SystemCard));
    await tester.tap(find.byType(CardMenuButton));
    expect(opened, isNotNull);
  });

  testWidgets('a shortcut without a menu never shows the button', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      host(
        ShortcutTile(
          icon: Icons.apps,
          label: 'All games',
          count: '1,307 games',
          onTap: () => tapped = true,
        ),
      ),
    );
    await hover(tester, find.byType(ShortcutTile));
    expect(find.byType(CardMenuButton), findsNothing);
    await tester.tap(find.text('All games'));
    expect(tapped, isTrue);
    expect(find.text('1,307 games'), findsOneWidget);
  });

  group('phone', () {
    Future<void> phone(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ListView(children: [child]))),
      );
    }

    testWidgets('a system row carries the counts, the heart and its menu', (
      tester,
    ) async {
      var opened = 0;
      Offset? menuAt;
      await phone(
        tester,
        SystemRow(
          name: 'gba',
          displayName: 'Pocket Advance With A Name Far Too Long For One Line',
          stats: scanned,
          consoleId: 5,
          favorite: true,
          onTap: () => opened++,
          onMenu: (at) => menuAt = at,
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('gba, 219 games, 3.0 GB'), findsOneWidget);
      expect(find.text('202/219'), findsOneWidget);
      expect(find.byIcon(Icons.favorite), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_horiz));
      expect(menuAt!.dx, greaterThan(300));
      expect(opened, 0);
      await tester.tap(find.text('gba, 219 games, 3.0 GB'));
      expect(opened, 1);
    });

    testWidgets('the folder name is left out when it repeats the label', (
      tester,
    ) async {
      await phone(
        tester,
        SystemRow(
          name: 'switch',
          displayName: 'switch',
          stats: scanned,
          consoleId: null,
          onTap: () {},
        ),
      );
      expect(find.text('219 games, 3.0 GB'), findsOneWidget);
      expect(find.text('No achievements to earn'), findsOneWidget);
    });

    testWidgets('a shortcut names itself with its count', (tester) async {
      await phone(
        tester,
        SizedBox(
          height: 58,
          width: 142,
          child: ShortcutTile(
            icon: Icons.bookmark_border,
            label: 'Want to Play',
            count: '64 games',
            onTap: () {},
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Want to Play'), findsOneWidget);
      expect(find.text('64 games'), findsOneWidget);
    });
  });

  testWidgets('a system on an unplugged drive says so and where it is', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SystemCard(
          name: 'gba',
          displayName: 'Pocket Advance',
          stats: scanned,
          consoleId: 5,
          place: '/media/games',
          offline: true,
          onTap: () {},
        ),
      ),
    );
    expect(find.textContaining('gba in /media/games'), findsOneWidget);
    expect(find.text('Not connected, 219 games'), findsOneWidget);
    expect(find.text('202/219'), findsNothing);
  });
}
