import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/cull_store.dart';
import 'package:rarm/services/ignored_candidates.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/library_folders.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/move_library_folder.dart';
import 'package:rarm/services/playlist_store.dart';
import 'package:rarm/services/scan_settings.dart';
import 'package:rarm/services/scraper/rom_path_key.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tmp;
  late Library lib;
  late String a;
  late String b;

  /// A system folder in [folder] with one game, on disk and in the library.
  Future<String> system(String folder, String name) async {
    final rom = File(p.join(folder, name, 'demo.gb'));
    await rom.create(recursive: true);
    await rom.writeAsString('rom');
    await lib.save(SystemData(
      systemId: '',
      systemPath: rom.parent.path,
      consoleId: 4,
      dismissedDuplicatePairs: {},
      games: [GameEntry.unscanned(rom.path, fileSize: 3)],
    ));
    return rom.parent.path;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('library_folders');
    lib = Library(baseDir: Directory(p.join(tmp.path, 'data')));
    a = p.join(tmp.path, 'a');
    b = p.join(tmp.path, 'b');
    await saveLibraryFolders([a, b]);
  });

  tearDown(() async {
    libraryFoldersListenable.value = const [];
    offlineFoldersListenable.value = const {};
    await tmp.delete(recursive: true);
  });

  test('the one folder of an older version becomes the first of the list',
      () async {
    SharedPreferences.setMockInitialValues({'last_folder': a});
    await initLibraryFolders();
    expect(libraryFoldersListenable.value, [a]);

    // Removing it must not bring the old setting back.
    await saveLibraryFolders([]);
    expect(await savedLibraryFolders(), isEmpty);
  });

  test('a folder can join only once, and not inside or around another', () {
    FolderClash? clash(String folder) => folderClash(folder, [a])?.$1;
    expect(clash('$a${p.separator}'), FolderClash.same);
    expect(clash(p.join(a, 'snes')), FolderClash.inside);
    expect(clash(tmp.path), FolderClash.around);
    expect(clash(b), isNull);
    // Only the start of the name is the same.
    expect(clash('${a}2'), isNull);
  });

  test('a whole drive can be a library folder', () {
    final root = p.rootPrefix(p.absolute('x'));
    final system = p.join(root, 'snes');
    expect(libraryFolderOf(system, [root]), root);
    expect(folderClash(root, [root])?.$1, FolderClash.same);
    expect(folderClash(system, [root])?.$1, FolderClash.inside);
    offlineFoldersListenable.value = {romPathKey(root)};
    expect(isOffline(p.join(system, 'demo.gb')), isTrue);
    offlineFoldersListenable.value = const {};
  });

  test('systems of every folder are listed, others are not', () async {
    final inA = await system(a, 'snes');
    final inB = await system(b, 'snes');
    await system(p.join(tmp.path, 'c'), 'snes');
    expect((await lib.summaries()).map((s) => s.systemPath),
        unorderedEquals([inA, inB]));
  });

  test('with the last folder removed no game is left in the library', () async {
    await system(a, 'snes');
    await saveLibraryFolders([]);
    expect(await lib.summaries(), isEmpty);
    await saveLibraryFolders([a]);
    expect(await lib.summaries(), hasLength(1));
  });

  test('an unplugged folder keeps its games through every cleanup', () async {
    final inA = await system(a, 'snes');
    final inB = await system(b, 'snes');
    await Directory(b).rename('$b-away');
    await lib.refreshMissingSystems();

    expect(offlineFoldersListenable.value, {romPathKey(b)});
    expect(isOffline(p.join(inB, 'demo.gb')), isTrue);
    expect(isOffline(inA), isFalse);
    expect(lib.isSystemMissing(inB), isFalse);
    expect(await lib.summaries(), hasLength(2));

    expect((await lib.filesIn(inB, {'.gb'})).single.size, 3);
    expect(await lib.pruneMissingSystems(), 0);
    expect(
        await lib.deleteRom(p.join(inB, 'demo.gb'),
            recycle: (_) async => true),
        isFalse);
    expect((await lib.load(inB)).games, hasLength(1));

    await Directory('$b-away').rename(b);
    await lib.refreshMissingSystems();
    expect(offlineFoldersListenable.value, isEmpty);
  });

  test('an empty place where a drive was mounted counts as unplugged',
      () async {
    await Directory(b).create();
    expect(await lib.isFolderConnected(b), isTrue, reason: 'nothing known yet');
    final inB = await system(b, 'snes');
    await Directory(inB).delete(recursive: true);
    expect(await lib.isFolderConnected(b), isFalse);
  });

  test('a system deleted from a connected folder is missing, not unplugged',
      () async {
    final inA = await system(a, 'snes');
    await system(a, 'nes');
    await Directory(inA).delete(recursive: true);
    await lib.refreshMissingSystems();
    expect(lib.isSystemMissing(inA), isTrue);
    expect(await lib.filesIn(inA, {'.gb'}), isEmpty);
  });

  test('a folder found elsewhere keeps everything known by path', () async {
    final inA = await system(a, 'snes');
    await system(b, 'snes');
    final rom = p.join(inA, 'demo.gb');
    final image = p.join(a, 'snes', 'media', 'cover.png');
    final store = PlaylistStore();
    final list = await store.create('Mine');
    await store.addMember(list.id, memberKeyFor(gameId: null, filePath: rom));
    await ScanSettings.setExcludedFiles([rom]);
    final key = memberKeyFor(gameId: null, filePath: rom);
    await CullStore().decide(key, CullVerdict.keep);
    await IgnoredCandidates.instance.ignore(key);
    final scraped = ScrapedStore(baseDir: tmp);
    await scraped.putAll({
      'es-de': [
        ScrapedGame(romPath: rom, title: 'Demo', images: {'cover': image}),
      ],
    });

    final to = p.join(tmp.path, 'new');
    await Directory(a).rename(to);
    expect(await systemsAlsoIn(a, to, library: lib), 1);
    expect(await systemsAlsoIn(a, tmp.path, library: lib), 0);
    await moveLibraryFolder(a, to, library: lib, scraped: scraped);

    final moved = p.join(to, 'snes', 'demo.gb');
    expect(libraryFoldersListenable.value, [to, b]);
    // From disk, so the old system file must be gone too.
    final fresh = Library(baseDir: Directory(p.join(tmp.path, 'data')));
    expect((await fresh.load(p.join(to, 'snes'))).games.single.filePath, moved);
    expect((await fresh.load(inA)).games, isEmpty);
    expect((await fresh.load(p.join(b, 'snes'))).games, hasLength(1));
    expect((await store.all()).firstWhere((l) => l.id == list.id).members,
        {memberKeyFor(gameId: null, filePath: moved)});
    final movedKey = memberKeyFor(gameId: null, filePath: moved);
    expect(await CullStore().decided(), {movedKey});
    expect(await IgnoredCandidates.instance.load(), {movedKey});
    expect(await ScanSettings.excludedFiles(), [moved]);
    final again = ScrapedStore(baseDir: tmp);
    await again.load();
    expect(again.get(moved)!.images['cover'],
        p.join(to, 'snes', 'media', 'cover.png'));
    expect(again.get(rom), isNull);
  });
}
