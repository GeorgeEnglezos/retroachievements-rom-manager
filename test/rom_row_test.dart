import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/rom_row.dart';
import 'package:rarm/services/disc_grouping.dart';
import 'package:rarm/services/storage_treemap.dart'
    show TreemapItem;

void main() {
  test('fromGroup collapses a Switch title onto its base, all paths kept', () {
    RomResult rom(String name, int size) =>
        RomResult(filePath: 'switch/$name', fileName: name)..fileSize = size;
    final update = rom('Sample Game [0100AAA0BBBC4800][v65536].nsp', 2);
    final base = rom('Sample Game [0100AAA0BBBC4000][v0].nsp', 10);
    final solo = rom('Other Game [0100DDD0EEEF2000][v0].nsp', 5);
    final rows = groupDiscs([update, base, solo]).map(RomRow.fromGroup).toList();

    expect(rows, hasLength(2));
    expect(rows.first.title, 'Sample Game');
    expect(rows.first.rom, same(base)); // the bootable part leads
    expect(rows.first.sizeBytes, 12);
    // Delete and exclude act on these, so an update is never left behind.
    expect(rows.first.paths, [base.filePath, update.filePath]);
    expect(rows.last.paths, [solo.filePath]);
  });

  test('fromRom carries identity, size, progress and the underlying rom', () {
    final rom = RomResult(filePath: r'C:\ROMs\GBA\Game (USA).gba',
        fileName: 'Game (USA).gba');
    rom.fileSize = 4194304;
    rom.gameId = 7;
    rom.earnedAchievements = 3;
    rom.achievementCount = 10; // RomResult.totalAchievements → achievementCount
    final row = RomRow.fromRom(rom);

    expect(row.filePath, rom.filePath);
    expect(row.title, isNotEmpty);
    expect(row.sizeBytes, 4194304);
    expect(row.earnedAchievements, 3);
    expect(row.totalAchievements, 10);
    expect(row.rom, same(rom));
    expect(row.sizeFraction, isNull);
    expect(row.showChevron, isFalse);
  });

  test('fromTreemap is a deletable file row when path is a file', () {
    final item = TreemapItem('Game.gba', 1000, path: r'C:\ROMs\GBA\Game.gba');
    final row = RomRow.fromTreemap(item, fraction: 0.5, isFolder: false);

    expect(row.title, 'Game.gba');
    expect(row.filePath, r'C:\ROMs\GBA\Game.gba');
    expect(row.sizeBytes, 1000);
    expect(row.sizeFraction, 0.5);
    // It opens the page of its game.
    expect(row.showChevron, isTrue);
    expect(row.rom, isNull);
  });

  test('fromTreemap folder row is non-selectable and drillable', () {
    final item = TreemapItem('GBA', 5000, path: r'C:\ROMs\GBA');
    final row = RomRow.fromTreemap(item, fraction: 1.0, isFolder: true);

    expect(row.filePath, isNull);
    expect(row.showChevron, isTrue);
    expect(row.sizeFraction, 1.0);
  });
}
