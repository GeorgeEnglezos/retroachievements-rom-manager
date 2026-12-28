import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/folder_stats.dart';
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
}
