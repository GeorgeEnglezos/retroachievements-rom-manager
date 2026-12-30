import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/achievement_stats.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/widgets/achievement_panel.dart';

Achievement _a(int i, {bool earned = false, String? type}) => Achievement(
  id: i,
  title: 'Quest $i',
  description: 'Do thing $i',
  points: 10,
  badgeName: '$i',
  displayOrder: i,
  numAwarded: 25,
  dateEarned: earned ? DateTime(2026, 9, 27) : null,
  type: type,
);

void main() {
  Widget host(List<Achievement> list, {int? players = 100}) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: 700,
          child: AchievementPanel(achievements: list, players: players),
        ),
      ),
    ),
  );

  final set30 = [for (var i = 0; i < 30; i++) _a(i, earned: i >= 26)];

  testWidgets('a long set shows the first 24, then all on "Show all"', (
    tester,
  ) async {
    await tester.pumpWidget(host(set30));
    expect(find.byType(AchievementBadge), findsNWidgets(kAchievementPreview));
    // Every earned one is in view, so the note counts against the whole set.
    expect(find.text('4 of 30 earned'), findsOneWidget);
    expect(
      find.text('6 locked achievements are in the full set.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Show all 30'));
    await tester.pump();
    expect(find.byType(AchievementBadge), findsNWidgets(30));
    expect(find.text('Show all 30'), findsNothing);
  });

  testWidgets('earned ones past the first 24 are counted in the note', (
    tester,
  ) async {
    await tester.pumpWidget(
      host([for (var i = 0; i < 30; i++) _a(i, earned: i < 28)]),
    );
    expect(find.text('24 of 28 earned shown'), findsOneWidget);
    expect(
      find.text('4 more earned and 2 locked achievements are in the full set.'),
      findsOneWidget,
    );
  });

  testWidgets('a short set has no "Show all"', (tester) async {
    await tester.pumpWidget(host([_a(1, earned: true), _a(2)]));
    expect(find.byType(AchievementBadge), findsNWidgets(2));
    expect(find.textContaining('Show all'), findsNothing);
    expect(find.text('1 of 2 earned'), findsOneWidget);
  });

  testWidgets('a set this file cannot earn is a plain padlocked list', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AchievementPanel(
              achievements: [_a(1, earned: true), _a(2)],
              players: 100,
              locked: true,
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
    expect(find.text('Quest 1'), findsOneWidget);
    expect(find.text('Do thing 1'), findsOneWidget);
    expect(find.text('10 points'), findsNWidgets(2));
    expect(find.textContaining('earned'), findsNothing);
    expect(find.text('Grid'), findsNothing);
  });

  testWidgets('clicking a badge shows its card with how many earned it', (
    tester,
  ) async {
    await tester.pumpWidget(
      host([_a(1, earned: true, type: 'win_condition'), _a(2)]),
    );
    expect(find.text('Do thing 1'), findsNothing);
    await tester.tap(find.byType(AchievementBadge).first);
    await tester.pump();
    expect(find.text('Do thing 1'), findsOneWidget);
    expect(find.text('10 points'), findsOneWidget);
    expect(
      find.text('Earned Sep 27, 2026. Earned by 25 players (25%).'),
      findsOneWidget,
    );
  });

  testWidgets('a locked badge without a player count drops the percent', (
    tester,
  ) async {
    await tester.pumpWidget(host([_a(1)], players: null));
    await tester.tap(find.byType(AchievementBadge));
    await tester.pump();
    expect(find.text('Not earned yet. Earned by 25 players.'), findsOneWidget);
  });

  testWidgets('the list view lists titles and still opens the card', (
    tester,
  ) async {
    await tester.pumpWidget(host([_a(1), _a(2)]));
    await tester.tap(find.text('List'));
    await tester.pump();
    expect(find.text('Quest 2'), findsOneWidget);
    await tester.tap(find.text('Quest 2'));
    await tester.pump();
    expect(find.text('Do thing 2'), findsNWidgets(2)); // row and card
  });
}
