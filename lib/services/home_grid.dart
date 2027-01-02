import 'dart:math';

import 'package:flutter/foundation.dart';

/// Home's grid: this many columns across, rows as far down as needed.
const int homeColumns = 24;

/// The tallest a section gets.
const int homeMaxRows = 60;

/// Where a section sits on the grid, in steps.
@immutable
class HomeRect {
  final int x, y, w, h;
  const HomeRect(this.x, this.y, this.w, this.h);

  /// Not placed yet.
  static const none = HomeRect(0, 0, 0, 0);

  int get right => x + w;
  int get bottom => y + h;

  /// Whether it is a place on the grid at all.
  bool get valid =>
      w > 0 && h > 0 && x >= 0 && y >= 0 && right <= homeColumns;

  bool overlaps(HomeRect o) =>
      x < o.right && o.x < right && y < o.bottom && o.y < bottom;

  HomeRect at(int x, int y) => HomeRect(x, y, w, h);

  @override
  bool operator ==(Object other) =>
      other is HomeRect &&
      other.x == x &&
      other.y == y &&
      other.w == w &&
      other.h == h;

  @override
  int get hashCode => Object.hash(x, y, w, h);

  @override
  String toString() => 'HomeRect($x, $y, $w, $h)';
}

/// The smallest a section may be: so wide, and at a width so tall.
typedef HomeMin = ({int w, int Function(int w) h});

/// [r] no smaller than [min] and inside the columns.
HomeRect fitRect(HomeRect r, HomeMin min) {
  final w = r.w.clamp(min.w, homeColumns);
  final least = min.h(w);
  return HomeRect(
    r.x.clamp(0, homeColumns - w),
    max(0, r.y),
    w,
    r.h.clamp(least, max(least, homeMaxRows)),
  );
}

/// [from] after an edge or a corner was pulled [dx] columns and [dy] rows.
/// [hx] and [hy] say which: -1 the left or top edge, 1 the right or bottom
/// one, 0 neither. The opposite edge stays where it is.
HomeRect pulledRect(
  HomeRect from, {
  required int hx,
  required int hy,
  required int dx,
  required int dy,
  required HomeMin min,
}) {
  var x = from.x, w = from.w;
  if (hx > 0) {
    w = (from.w + dx).clamp(min.w, max(min.w, homeColumns - from.x));
  } else if (hx < 0) {
    x = (from.x + dx).clamp(0, max(0, from.right - min.w));
    w = from.right - x;
  }
  final least = min.h(w);
  var y = from.y, h = max(from.h, least);
  if (hy > 0) {
    h = (from.h + dy).clamp(least, max(least, homeMaxRows));
  } else if (hy < 0) {
    y = (from.y + dy).clamp(0, max(0, from.bottom - least));
    h = max(least, from.bottom - y);
  }
  return fitRect(HomeRect(x, y, w, h), min);
}

int _byPlace(HomeRect a, HomeRect b) =>
    a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x);

/// [ids] from the top down, in a row from the left.
List<int> idsByPlace(Map<int, HomeRect> rects) => rects.keys.toList()
  ..sort((a, b) {
    final by = _byPlace(rects[a]!, rects[b]!);
    return by != 0 ? by : a.compareTo(b);
  });

/// [rects] with no two overlapping. [winner] stays where it is; what is in
/// the way moves down, and pushes what is under it down in turn. Nothing ever
/// moves up or sideways.
Map<int, HomeRect> settled(Map<int, HomeRect> rects, [int? winner]) {
  final placed = <int, HomeRect>{};
  if (rects[winner] case final r?) placed[winner!] = r;
  for (final id in idsByPlace(rects)) {
    if (id == winner) continue;
    var r = rects[id]!;
    for (;;) {
      final under = placed.values.where(r.overlaps);
      if (under.isEmpty) break;
      r = r.at(r.x, under.map((o) => o.bottom).reduce(max));
    }
    placed[id] = r;
  }
  return {for (final id in rects.keys) id: placed[id]!};
}

/// The first row under everything.
int bottomOf(Iterable<HomeRect> rects) =>
    rects.fold(0, (low, r) => max(low, r.bottom));

/// A free place for a new section [w] by [h]: at the left, under the rest.
HomeRect freePlace(Iterable<HomeRect> rects, int w, int h) =>
    HomeRect(0, bottomOf(rects), w, h);

/// [rects] without the [hidden] ones, and without the rows only those took
/// up. Rows nothing was in stay: the user left them empty.
Map<int, HomeRect> closeGaps(Map<int, HomeRect> rects, Set<int> hidden) {
  Set<int> rows(bool Function(int id) of) => {
        for (final e in rects.entries)
          if (of(e.key))
            for (var y = e.value.y; y < e.value.bottom; y++) y,
      };
  final cut = rows(hidden.contains).difference(rows((id) => !hidden.contains(id)));
  return {
    for (final e in rects.entries)
      if (!hidden.contains(e.key))
        e.key: e.value.at(
            e.value.x, e.value.y - cut.where((row) => row < e.value.y).length),
  };
}
