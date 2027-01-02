import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/launch_history.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final history = LaunchHistory.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    history.clear();
  });

  test('a start is written down only when the program started', () async {
    var told = 0;
    void listen() => told++;
    history.addListener(listen);
    addTearDown(() => history.removeListener(listen));

    expect(await history.tracking('/r/Moss.sfc', Future.value(false)), isFalse);
    expect((await history.load()).isEmpty, isTrue);
    expect(told, 0);

    expect(await history.tracking('/r/Moss.sfc', Future.value(true)), isTrue);
    await history.record('/r/Fern.sfc', DateTime(2026, 3, 1));
    await history.record('/r/Moss.sfc', DateTime(2026, 3, 2));
    expect(told, 3);

    // Read again from what was saved.
    history.clear();
    final all = await history.load();
    expect(all.counts, {'/r/Moss.sfc': 2, '/r/Fern.sfc': 1});
    expect(all.last['/r/Moss.sfc'], DateTime(2026, 3, 2));
    expect([for (final s in all.starts.take(2)) s.path],
        ['/r/Moss.sfc', '/r/Fern.sfc']);
    final saved = jsonDecode((await SharedPreferences.getInstance())
        .getString(PrefKeys.launchHistory)!) as Map;
    expect(saved['games']['/r/Fern.sfc'],
        {'n': 1, 'last': DateTime(2026, 3, 1).millisecondsSinceEpoch});
    expect(saved['starts'], hasLength(3));
  });

  test('the list of starts is capped, a game\'s count never is', () async {
    final day = DateTime(2026);
    for (var i = 0; i < LaunchHistory.limit + 5; i++) {
      await history.record(i == 0 ? '/r/First.sfc' : '/r/Moss.sfc',
          day.add(Duration(minutes: i)));
    }
    final all = await history.load();
    expect(all.starts, hasLength(LaunchHistory.limit));
    expect(all.starts.any((s) => s.path == '/r/First.sfc'), isFalse);
    expect(all.counts,
        {'/r/First.sfc': 1, '/r/Moss.sfc': LaunchHistory.limit + 4});
    expect(all.last['/r/First.sfc'], day);
  });

  test('a moved file keeps its starts, a broken record starts over', () async {
    await history.record('/r/Moss.sfc', DateTime(2026, 3, 1));
    await history.record('/r/Fern.sfc', DateTime(2026, 3, 2));
    final (a, b) = (
      memberKeyFor(gameId: null, filePath: '/r/Moss.sfc'),
      memberKeyFor(gameId: null, filePath: '/s/Moss.sfc'),
    );
    await history.renameAll((key) => key == a ? b : key);
    final all = await history.load();
    expect(all.counts.keys, unorderedEquals(['/s/Moss.sfc', '/r/Fern.sfc']));
    expect([for (final s in all.starts) s.path],
        ['/r/Fern.sfc', '/s/Moss.sfc']);

    SharedPreferences.setMockInitialValues(
        {PrefKeys.launchHistory: '{"games": {"/a": {"n": "x"}}, "starts": 4'});
    history.clear();
    expect((await history.load()).isEmpty, isTrue);
    SharedPreferences.setMockInitialValues(
        {PrefKeys.launchHistory: '{"games": {"/a": 3}, "starts": [1, {}]}'});
    history.clear();
    expect((await history.load()).starts, isEmpty);
  });
}
