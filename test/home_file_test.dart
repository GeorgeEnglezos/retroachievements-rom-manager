import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/services/home_content.dart';
import 'package:rarm/services/home_dashboard.dart';
import 'package:rarm/services/home_file.dart';
import 'package:rarm/services/home_layout.dart';
import 'package:rarm/services/playlist_store.dart';

RomResult _rom(String path, {int? id}) =>
    RomResult(filePath: path, fileName: p.basename(path))..gameId = id;

HomeContent _library(List<RomResult> games, List<HomeSystem> systems,
        [List<Playlist> playlists = const []]) =>
    HomeContent.build(
      dashboard: buildHomeDashboard(const []),
      games: games,
      systems: systems,
      playlists: playlists,
      day: DateTime(2026, 5, 5),
    );

Playlist _list(String id, String name) =>
    Playlist(id: id, name: name, builtin: false);

Future<String?> _noPicture(List<int> bytes, String extension) async => null;

void main() {
  final moss = _rom('/home/someone/roms/snes/Moss.sfc', id: 7);
  final fern = _rom('/home/someone/roms/snes/Fern.sfc');
  final mine = _library(
    [moss, fern],
    [
      (paths: ['/home/someone/roms/snes'], name: 'Snow', consoleId: 3, games: 2),
    ],
    [_list('101', 'Rainy days')],
  );
  final home = HomeLayout(
    header: HomeHeader(title: 'Mine', game: HomeGame.of(fern, 'Fern')),
    sections: [
      HomeSection(
          id: 1,
          kind: HomeKind.gameGrid,
          design: HomeDesign.grid,
          grid: HomeGameGrid(columns: 2, rows: 1, slots: [
            HomeSlot(HomeGame.of(moss, 'Moss')),
            HomeSlot(HomeGame.of(fern, 'Fern')),
          ])),
      const HomeSection(
          id: 2,
          kind: HomeKind.ownRow,
          design: HomeDesign.covers,
          rules: HomeRules(
              systems: {'/home/someone/roms/snes'}, playlists: {'101'})),
      const HomeSection(
          id: 3,
          kind: HomeKind.playlist,
          design: HomeDesign.covers,
          playlistId: '101'),
    ],
  ).arranged();

  test('comes back the same in the same library', () async {
    final back = await importHome(await exportHome(home, mine), mine,
        keepPicture: _noPicture);
    expect(back.layout.encode(), home.encode());
    expect(back.missing, 0);
  });

  test('says nothing about where the games are kept', () async {
    expect(await exportHome(home, mine), isNot(contains('someone')));
  });

  test('finds games, systems and playlists of another library', () async {
    final theirMoss = _rom('/x/Super/Moss (Europe).sfc', id: 7);
    final theirFern = _rom('/x/Super/fern.sfc');
    final theirs = _library(
      // A file of the same name on another console is another game.
      [_rom('/x/gb/Fern.sfc'), theirMoss, theirFern],
      [
        (paths: ['/x/gb'], name: 'Pocket', consoleId: 4, games: 1),
        (paths: ['/x/Super'], name: 'Snow', consoleId: 3, games: 2),
      ],
      [_list('555', 'rainy days')],
    );
    final (:layout, :missing) = await importHome(
        await exportHome(home, mine), theirs,
        keepPicture: _noPicture);
    expect(missing, 0);
    expect(theirs.gameOf(layout.header.game), theirFern);
    expect([for (final c in theirs.cellsOf(layout.sections[0])) c.rom],
        [theirMoss, theirFern]);
    expect(layout.sections[1].rules!.systems, {'/x/Super'});
    expect(layout.sections[1].rules!.playlists, {'555'});
    expect(layout.sections[2].playlistId, '555');
  });

  test('counts games that are not there once, and a system that is not there '
      'does not become every system', () async {
    final empty = _library([_rom('/x/gb/Kelp.gb')], [
      (paths: ['/x/gb'], name: 'Pocket', consoleId: 4, games: 1),
    ]);
    final (:layout, :missing) = await importHome(
        await exportHome(home, mine), empty,
        keepPicture: _noPicture);
    expect(missing, 2);
    expect(layout.sections[0].grid!.cells.first!.game.title, 'Moss');
    expect(empty.gamesOf(layout.sections[1]), isEmpty);
  });

  test('carries the pictures, and takes no path from the file', () async {
    final dir = Directory.systemTemp.createTempSync('home_file');
    addTearDown(() => dir.deleteSync(recursive: true));
    final picture = File(p.join(dir.path, '5.png'))..writeAsBytesSync([1, 2]);
    HomeSection section(int id, String image) => HomeSection(
        id: id,
        kind: HomeKind.picture,
        design: HomeDesign.image,
        image: image);
    final raw = await exportHome(
        HomeLayout(sections: [
          section(1, picture.path),
          section(2, p.join(dir.path, 'gone.png')),
        ]),
        mine);
    final kept = <(List<int>, String)>[];
    final (:layout, missing: _) =
        await importHome(raw, mine, keepPicture: (bytes, extension) async {
      kept.add((bytes, extension));
      return '/app/new$extension';
    });
    expect(kept.single.$1, [1, 2]);
    expect([for (final s in layout.sections) s.image], ['/app/new.png', null]);
  });

  test('refuses what is not a Home', () async {
    for (final raw in [
      'hello',
      '[]',
      '{"sections":[]}',
      '{"rarm":"home"}',
      jsonEncode({'rarm': 'home', 'sections': 3}),
    ]) {
      await expectLater(importHome(raw, mine, keepPicture: _noPicture),
          throwsFormatException);
    }
  });

  test('odd parts are left out', () async {
    final raw = jsonEncode({
      'rarm': 'home',
      'header': {'game': 4},
      'pictures': {'a.png': '%%', 'b': 3},
      'playlists': [],
      'sections': [
        5,
        {'id': 1, 'kind': 'text', 'game': {'path': 3}, 'rules': {'systems': [1]}},
        {'id': 2, 'kind': 'picture', 'image': '/etc/secret.png'},
      ],
    });
    final (:layout, missing: _) =
        await importHome(raw, mine, keepPicture: _noPicture);
    expect(layout.sections, hasLength(2));
    expect(layout.sections.last.image, isNull);
  });
}
