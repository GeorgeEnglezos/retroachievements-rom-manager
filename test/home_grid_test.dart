import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/home_grid.dart';

final HomeMin _min = (w: 2, h: (_) => 2);

/// Fails when two of [rects] overlap or one is off the columns.
void expectClear(Map<int, HomeRect> rects) {
  final list = rects.entries.toList();
  for (final (i, a) in list.indexed) {
    expect(a.value.valid, isTrue, reason: '${a.key} is at ${a.value}');
    for (final b in list.skip(i + 1)) {
      expect(a.value.overlaps(b.value), isFalse,
          reason: '${a.key} ${a.value} is over ${b.key} ${b.value}');
    }
  }
}

void main() {
  // Three in a column on the left, one beside them.
  const base = {
    1: HomeRect(0, 0, 12, 4),
    2: HomeRect(0, 4, 12, 4),
    3: HomeRect(0, 8, 12, 4),
    4: HomeRect(12, 0, 12, 4),
  };

  test('what a section lands on moves down and pushes on in turn', () {
    final after = settled({...base, 3: const HomeRect(0, 0, 12, 4)}, 3);
    expect(after[3], const HomeRect(0, 0, 12, 4));
    expect(after[1], const HomeRect(0, 4, 12, 4));
    expect(after[2], const HomeRect(0, 8, 12, 4));
    // Not in the way: it stays.
    expect(after[4], base[4]);
    expectClear(after);
  });

  test('the one that moved wins, also over a section above it', () {
    // 2 is dropped on the lower half of 1.
    final after = settled({...base, 2: const HomeRect(0, 2, 12, 4)}, 2);
    expect(after[2], const HomeRect(0, 2, 12, 4));
    expect(after[1]!.y, 6);
    expect(after[3]!.y, 10);
    expectClear(after);
  });

  test('moving on from the start layout puts back what was pushed', () {
    final over = settled({...base, 4: const HomeRect(0, 0, 12, 4)}, 4);
    expect(over[1], isNot(base[1]));
    // The drag goes on to a free place: worked out from the start again.
    final away = settled({...base, 4: const HomeRect(12, 20, 12, 4)}, 4);
    expect({for (final id in [1, 2, 3]) id: away[id]},
        {for (final id in [1, 2, 3]) id: base[id]});
  });

  test('empty rows stay: nothing moves up by itself', () {
    const spaced = {1: HomeRect(0, 0, 24, 4), 2: HomeRect(0, 30, 24, 4)};
    expect(settled(spaced, 1), spaced);
    expect(settled(spaced), spaced);
  });

  test('a section stops at its smallest size and at the columns', () {
    expect(fitRect(const HomeRect(20, -3, 30, 0), _min),
        const HomeRect(0, 0, homeColumns, 2));
    expect(fitRect(const HomeRect(23, 5, 6, 3), _min),
        const HomeRect(18, 5, 6, 3));
    expect(fitRect(const HomeRect(0, 0, 4, 500), _min).h, homeMaxRows);

    const from = HomeRect(6, 6, 6, 6);
    HomeRect pull(int hx, int hy, int dx, int dy) =>
        pulledRect(from, hx: hx, hy: hy, dx: dx, dy: dy, min: _min);
    // The bottom right corner: the top left one stays.
    expect(pull(1, 1, 3, -2), const HomeRect(6, 6, 9, 4));
    expect(pull(1, 1, -50, -50), HomeRect(6, 6, _min.w, _min.h(0)));
    expect(pull(1, 1, 50, 0).right, homeColumns);
    // The top left corner: the bottom right one stays.
    expect(pull(-1, -1, -2, -3), const HomeRect(4, 3, 8, 9));
    expect(pull(-1, -1, 50, 50), const HomeRect(10, 10, 2, 2));
    expect(pull(-1, -1, -50, -50), const HomeRect(0, 0, 12, 12));
    // An edge changes one side only.
    expect(pull(0, 1, 9, 2), const HomeRect(6, 6, 6, 8));
    expect(pull(-1, 0, 1, 9), const HomeRect(7, 6, 5, 6));
  });

  test('a design that needs more height when narrow gets it', () {
    final HomeMin numbers = (w: 3, h: (w) => w >= 12 ? 5 : 12);
    const wide = HomeRect(0, 0, 12, 5);
    final narrow =
        pulledRect(wide, hx: 1, hy: 0, dx: -6, dy: 0, min: numbers);
    expect(narrow, const HomeRect(0, 0, 6, 12));
  });

  test('no two sections overlap after any move or resize', () {
    final random = Random(7);
    var rects = {
      for (var i = 0; i < 9; i++) i: HomeRect(0, i * 4, 8 + i, 4),
    };
    for (var step = 0; step < 300; step++) {
      final id = random.nextInt(rects.length);
      final from = rects[id]!;
      final to = random.nextBool()
          ? fitRect(from.at(random.nextInt(30) - 3, random.nextInt(40) - 3),
              _min)
          : pulledRect(
              from,
              hx: random.nextInt(3) - 1,
              hy: random.nextInt(3) - 1,
              dx: random.nextInt(21) - 10,
              dy: random.nextInt(21) - 10,
              min: _min,
            );
      rects = settled({...rects, id: to}, id);
      expect(rects[id], to, reason: 'the one that changed wins');
      expectClear(rects);
    }
  });

  test('a new section goes to the left, under everything', () {
    expect(freePlace(base.values, 24, 10), const HomeRect(0, 12, 24, 10));
    expect(freePlace(const [], 12, 5), const HomeRect(0, 0, 12, 5));
  });

  test('rows only hidden sections took up are closed, empty ones kept', () {
    const rects = {
      1: HomeRect(0, 0, 24, 4),
      // Hidden, with nothing beside it.
      2: HomeRect(0, 4, 24, 6),
      // Rows 10 and 11 were left empty by the user.
      3: HomeRect(0, 12, 12, 4),
      // Hidden, but 3 stands on the same rows.
      4: HomeRect(12, 12, 12, 4),
      5: HomeRect(0, 16, 24, 4),
    };
    final shown = closeGaps(rects, {2, 4});
    expect(shown.keys, [1, 3, 5]);
    expect(shown[1]!.y, 0);
    expect(shown[3]!.y, 6);
    expect(shown[5]!.y, 10);
    expectClear(shown);
    expect(closeGaps(rects, const {}), rects);
  });

  test('the order of a phone is the grid read like a page', () {
    expect(
        idsByPlace(const {
          1: HomeRect(12, 0, 12, 4),
          2: HomeRect(0, 4, 12, 4),
          3: HomeRect(0, 0, 12, 4),
        }),
        [3, 1, 2]);
  });
}
