import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/widgets/bigpicture/couch_hero.dart';

RomResult _g(String path, String title, {int earned = 30, int total = 34}) =>
    RomResult(filePath: path, fileName: '$title.sfc')
      ..gameTitle = title
      ..consoleName = 'Test Console'
      ..earnedAchievements = earned
      ..achievementCount = total;

void main() {
  Widget host(CouchHero hero) => MaterialApp(
    home: Scaffold(body: SizedBox(width: 560, child: hero)),
  );

  CouchHero hero({
    VoidCallback? onPlay,
    VoidCallback? onDetails,
    VoidCallback? onIgnore,
    RomResult? rom,
  }) => CouchHero(
    rom: rom ?? _g('/a.sfc', 'Alpha Quest'),
    title: 'Closest to mastery',
    onPlay: onPlay ?? () {},
    onDetails: onDetails ?? () {},
    onIgnore: onIgnore ?? () {},
  );

  testWidgets('long-pressing the card and choosing the menu item ignores it', (
    tester,
  ) async {
    var ignored = false;
    await tester.pumpWidget(host(hero(onIgnore: () => ignored = true)));

    await tester.longPress(find.text('Test Console'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not interested, show next'));
    await tester.pumpAndSettle();

    expect(ignored, isTrue);
  });

  testWidgets('the three-dot button opens the same menu', (tester) async {
    var ignored = false;
    await tester.pumpWidget(host(hero(onIgnore: () => ignored = true)));

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not interested, show next'));
    await tester.pumpAndSettle();

    expect(ignored, isTrue);
  });

  testWidgets('Play and Details fire their own actions', (tester) async {
    var played = 0, detailed = 0;
    await tester.pumpWidget(
      host(hero(onPlay: () => played++, onDetails: () => detailed++)),
    );

    await tester.tap(find.text('Play'));
    await tester.tap(find.text('Details'));
    await tester.pump();

    expect((played, detailed), (1, 1));
    expect(find.text('Not interested, show next'), findsNothing);
  });

  testWidgets('a long name takes the whole row, past the text column', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(hero(rom: _g('/c.sfc', 'A Very Long Name Of A Game Here'))),
    );
    final name = tester.getSize(find.text('A Very Long Name Of A Game Here'));
    expect(name.width, greaterThan(CouchHero.textWidthFor(524)));
  });

  testWidgets('the three-dot button sits in the card corner, above the name', (
    tester,
  ) async {
    await tester.pumpWidget(host(hero()));
    final menu = tester.getRect(find.byIcon(Icons.more_horiz));
    expect(menu.right, inInclusiveRange(560 - 40, 560 - 12));
    expect(menu.top, lessThan(tester.getTopLeft(find.text('Test Console')).dy));
    expect(menu.left, greaterThan(tester.getTopRight(find.text('Alpha Quest')).dx));
  });
}
