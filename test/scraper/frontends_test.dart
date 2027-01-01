import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/scraper/es_de.dart';
import 'package:rarm/services/scraper/frontend.dart';
import 'package:rarm/services/scraper/frontend_import.dart';
import 'package:rarm/services/scraper/launchbox.dart';
import 'package:rarm/services/scraper/pegasus.dart';
import 'package:rarm/services/scraper/retroarch.dart';
import 'package:rarm/services/scraper/rom_index.dart';
import 'package:rarm/services/scraper/scraper_lists.dart';

/// Each app is given a made-up copy of its folders and the same library.
void main() {
  late Directory tmp;
  late String roms; // the library
  late String app; // the other app's data folder
  late List<String> problems;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('frontends');
    roms = p.join(tmp.path, 'roms');
    app = p.join(tmp.path, 'app');
    problems = [];
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String write(String base, String rel, [String content = 'x']) {
    final file = File(p.normalize(p.join(base, rel)))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  /// What [frontend] says about each of the ROMs [names], by ROM name.
  Map<String, ScrapedGame> read(Frontend frontend, List<String> names,
      {String? folder, Map<String, int> consoles = const {}}) {
    final paths = {for (final n in names) p.normalize(p.join(roms, n)): n};
    expect(frontend.isAt(folder ?? app), isTrue);
    return {
      for (final g in frontend.read(folder ?? app,
          RomIndex(roms, paths.keys, consoles: consoles), problems.add))
        paths[g.romPath]!: g,
    };
  }

  group('Scraping tools', () {
    test('reads lists beside the ROMs, matching file names in any case', () {
      final cover = write(roms, 'psx/media/box.webp');
      write(roms, 'psx/gamelist.xml', '''
<gameList>
  <game><path>./RACER.zip</path><name>Racer</name>
    <thumbnail>./media/box.webp</thumbnail></game>
  <game><path>./Ghost.zip</path><name>Ghost</name></game>
</gameList>''');
      write(roms, 'ps3/Sys.dat', '''
<datafile><game name="Puzzler"><manufacturer>Acme</manufacturer>
  <rom name="Puzzler.iso" size="1"/></game></datafile>''');
      final snap = write(roms, 'ps3/media/screenshot/Puzzler.webp');

      final games = read(const ScraperLists(), ['psx/Racer.zip', 'ps3/puzzler.iso'],
          folder: roms);
      expect(games.keys, unorderedEquals(['psx/Racer.zip', 'ps3/puzzler.iso']));
      expect(games['psx/Racer.zip']!.images['boxart'], cover);
      expect(games['ps3/puzzler.iso']!.publisher, 'Acme');
      expect(games['ps3/puzzler.iso']!.images['screenshot'], snap);
    });

    test('fills what a frontend dropped from ARRM\'s own copy', () {
      final cart = write(roms, 'psx/media/cart.png');
      write(roms, 'psx/gamelist.xml',
          '<gameList><game><path>./Racer.zip</path><name>Racer</name></game></gameList>');
      write(roms, 'psx/gamelist_ARRM.xml', '''
<gameList><game><path>./Racer.zip</path><name>Racer</name>
  <cartridge>./media/cart.png</cartridge></game></gameList>''');
      final rom = p.normalize(p.join(roms, 'psx/Racer.zip'));
      final found = readFrontends(
          RomIndex(roms, [rom]), (_) => [roms], problems.add);
      expect(found.single.games.single.images['media'], cart);
      expect(found.single.name, 'ARRM');
    });

    test('is called after the tools that signed the lists', () {
      String nameOf(Map<String, String> lists) {
        if (Directory(roms).existsSync()) {
          Directory(roms).deleteSync(recursive: true);
        }
        lists.forEach((rel, text) => write(roms, rel, text));
        return readFrontends(
                RomIndex(roms, [
                  p.join(roms, 'psx', 'Racer.zip'),
                  p.join(roms, 'snes', 'Puzzler.sfc'),
                ]),
                (_) => [roms],
                problems.add)
            .single
            .name;
      }

      const game = '<game><path>./Racer.zip</path><name>Racer</name></game>';
      const signed = '<gameList><provider><software>Skraper</software>'
          '</provider>$game</gameList>';
      String dat(String author) =>
          '<datafile><header><author>$author</author></header>'
          '<game name="Puzzler"><rom name="Puzzler.sfc"/></game></datafile>';

      expect(nameOf({'psx/gamelist.xml': signed}), 'Skraper');
      expect(nameOf({'snes/list.dat': dat('Skraper')}), 'Skraper');
      expect(nameOf({'psx/gamelist.xml': signed, 'snes/list.dat': dat('Ann')}),
          'Skraper and others');
      expect(nameOf({'psx/gamelist.xml': '<gameList>$game</gameList>'}),
          const ScraperLists().name);
    });

    test('reads Batocera\'s extra pictures', () {
      final logo = write(roms, 'psx/images/Racer-wheel.png');
      final cart = write(roms, 'psx/images/Racer-cartridge.png');
      write(roms, 'psx/gamelist.xml', '''
<gameList><game><path>./Racer.zip</path>
  <marquee>./images/gone.png</marquee>
  <wheel>./images/Racer-wheel.png</wheel>
  <cartridge>./images/Racer-cartridge.png</cartridge>
</game></gameList>''');
      expect(
          read(const ScraperLists(), ['psx/Racer.zip'],
              folder: roms)['psx/Racer.zip']!
              .images,
          {'marquee': logo, 'media': cart});
    });

    test('reads lists kept away from the ROMs, by system folder', () {
      final byRom = write(roms, 'psx/images/Racer.png');
      final byList = write(app, 'psx/images/Puzzler.png');
      write(app, 'psx/gamelist.xml', '''
<gameList>
  <game><path>./Racer.zip</path><image>./images/Racer.png</image></game>
  <game><path>./Puzzler.zip</path><image>./images/Puzzler.png</image></game>
</gameList>''');
      final games =
          read(const ScraperLists(), ['psx/Racer.zip', 'psx/Puzzler.zip']);
      expect(games['psx/Racer.zip']!.images, {'screenshot': byRom});
      expect(games['psx/Puzzler.zip']!.images, {'screenshot': byList});
    });

    test('takes a .dat for a list only when it is one', () {
      write(roms, 'psx/list.dat', '<?xml version="1.0"?>\n<datafile/>');
      write(roms, 'pc/save.dat', 'not xml at all');
      File(p.join(roms, 'pc', 'level.dat')).writeAsBytesSync([0, 255, 128, 7]);
      expect(
          findScrapeSources(Directory(roms)).map((f) => p.basename(f.path)),
          ['list.dat']);
    });

    test('believes the newest of two lists about a game', () {
      for (final (name, title, year) in [
        ('a.backup.dat', 'Old', 2020),
        ('b.dat', 'New', 2024),
        ('c.backup.dat', 'Older', 2010),
      ]) {
        File(write(roms, 'psx/$name',
                '<datafile><game name="$title"><rom name="Racer.zip"/></game></datafile>'))
            .setLastModifiedSync(DateTime(year));
      }
      final found = readFrontends(
          RomIndex(roms, [p.join(roms, 'psx', 'Racer.zip')]),
          (f) => [roms],
          problems.add);
      expect(found.single.games.single.title, 'New');
    });

    test('reports a broken list and still reads the others', () {
      write(roms, 'nes/gamelist.xml', '<gameList><game>');
      write(roms, 'psx/gamelist.xml',
          '<gameList><game><path>./Racer.zip</path></game></gameList>');
      final games = read(const ScraperLists(), ['psx/Racer.zip'], folder: roms);
      expect(games, hasLength(1));
      expect(problems.single, contains('nes'));
    });
  });

  group('ES-DE', () {
    test('joins the details in its lists with the pictures beside them', () {
      write(app, 'settings/es_settings.xml',
          '<?xml version="1.0"?>\n<bool name="A" value="true" />\n'
          '<string name="MediaDirectory" value="" />');
      // It can put this element next to the list instead of inside it.
      write(app, 'gamelists/psx/gamelist.xml', '''
<?xml version="1.0"?>
<alternativeEmulator><label>Other</label></alternativeEmulator>
<gameList><game><path>./sub/Racer.chd</path><name>Racer</name>
  <desc>Fast.</desc></game></gameList>''');
      final cover = write(app, 'downloaded_media/psx/covers/sub/Racer.png');
      final snap = write(app, 'downloaded_media/psx/screenshots/Puzzler.jpg');
      write(app, 'downloaded_media/psx/covers/Racer.png'); // another folder's

      final games =
          read(const EsDe(), ['psx/sub/Racer.chd', 'psx/Puzzler.chd']);
      expect(games['psx/sub/Racer.chd']!.desc, 'Fast.');
      expect(games['psx/sub/Racer.chd']!.images, {'boxart': cover});
      expect(games['psx/Puzzler.chd']!.images, {'screenshot': snap});
      expect(problems, isEmpty);
    });

    test('follows a moved media folder', () {
      final media = p.join(tmp.path, 'elsewhere');
      write(app, 'settings/es_settings.xml',
          '<string name="MediaDirectory" value="$media" />');
      final cover = write(media, 'psx/covers/Racer.png');
      expect(read(const EsDe(), ['psx/Racer.chd'])['psx/Racer.chd']!.images,
          {'boxart': cover});
    });

    test('gives every disc the pictures of its playlist', () {
      write(app, 'settings/es_settings.xml', '');
      final shared = write(app, 'downloaded_media/psx/covers/Racer.png');
      final folder = write(app, 'downloaded_media/psx/covers/Quest.m3u.png');
      final games = read(const EsDe(), [
        'psx/Racer (Disc 1).chd',
        'psx/Racer (Disc 2).chd',
        'psx/Quest.m3u/Quest (Disc 1).chd',
      ]);
      expect(games['psx/Racer (Disc 2).chd']!.images, {'boxart': shared});
      expect(games['psx/Quest.m3u/Quest (Disc 1).chd']!.images,
          {'boxart': folder});
      expect(games, hasLength(3));
    });
  });

  group('RetroArch', () {
    test('finds thumbnails by file name and by playlist title', () {
      final byFile = write(app,
          'thumbnails/Nintendo - Nintendo Entertainment System/Named_Boxarts/Racer _ Co.png');
      final byTitle = write(
          app, 'thumbnails/Sony - PlayStation/Named_Snaps/Puzzler_ Two (EU).png');
      write(
          app,
          'playlists/Sony - PlayStation.lpl',
          jsonEncode({
            'items': [
              {
                'path': '${p.join(roms, 'psx', 'pz2.zip')}#pz2.cue',
                'label': 'Puzzler: Two (EU)',
              },
            ],
          }));
      write(app, 'playlists/old.lpl', 'a path\na title\n');

      final games = read(const RetroArch(),
          ['nes/Racer & Co.zip', 'psx/pz2.zip', 'snes/Racer & Co.zip']);
      expect(games['nes/Racer & Co.zip']!.images, {'boxart': byFile});
      expect(games['psx/pz2.zip']!.images, {'screenshot': byTitle});
      expect(games, hasLength(2)); // the other console's game has none
      expect(problems.single, contains('old.lpl'));
    });

    test('uses the folder and console the user chose', () {
      write(app, 'retroarch.cfg', 'thumbnails_directory = ":\\art"\n');
      final cover =
          write(app, 'art/Sony - PlayStation/Named_Boxarts/Racer.png');
      expect(
          read(const RetroArch(), ['Discs/Racer.chd'], consoles: {'discs': 12})[
                  'Discs/Racer.chd']!
              .images,
          {'boxart': cover});
    });
  });

  group('Pegasus', () {
    test('reads the list and both kinds of pictures', () {
      final cover = write(roms, 'psx/media/Racer/boxFront.png');
      final snap = write(roms, 'psx/art/snap.png');
      write(roms, 'psx/metadata.pegasus.txt', '''
collection: PlayStation
assets.logo: art/snap.png

# a comment
game: The Racer
file: Racer.chd
developer: Acme
rating: 80%
description: First line
  goes on.
  .
  New paragraph.
assets.screenshot: ./art/snap.png
assets.logo: https://example.com/logo.png

game: Quest
files:
  Quest (Disc 1).chd
  Quest (Disc 2).chd
''');
      final games = read(
          const Pegasus(),
          [
            'psx/Racer.chd',
            'psx/Quest (Disc 1).chd',
            'psx/Quest (Disc 2).chd'
          ],
          folder: roms);
      final racer = games['psx/Racer.chd']!;
      expect(racer.title, 'The Racer');
      expect(racer.developer, 'Acme');
      expect(racer.rating, '0.80');
      expect(racer.desc, 'First line goes on.\n\nNew paragraph.');
      expect(racer.images, {'boxart': cover, 'screenshot': snap});
      expect(games['psx/Quest (Disc 2).chd']!.title, 'Quest');
    });

    test('follows game_dirs.txt from its settings folder', () {
      write(roms, 'psx/metadata.txt', 'game: Racer\nfile: Racer.chd\n');
      write(app, 'game_dirs.txt', '${p.join(roms, 'psx')}\n');
      expect(read(const Pegasus(), ['psx/Racer.chd']), hasLength(1));
    });
  });

  group('LaunchBox', () {
    const id = '0a1b2c3d-1111-2222-3333-444455556666';

    test('reads details, discs and pictures', () {
      write(app, 'Data/Platforms/Sony Playstation.xml', '''
<?xml version="1.0" standalone="yes"?>
<LaunchBox>
  <Game><ID>$id</ID><Title>Racer: Two</Title>
    <ApplicationPath>..\\roms\\psx\\r2 (Disc 1).chd</ApplicationPath>
    <Notes>Fast.</Notes><CommunityStarRating>4.5</CommunityStarRating>
    <ReleaseDate>1997-03-01T00:00:00-08:00</ReleaseDate></Game>
  <AdditionalApplication><GameID>$id</GameID>
    <ApplicationPath>..\\roms\\psx\\r2 (Disc 2).chd</ApplicationPath>
  </AdditionalApplication>
</LaunchBox>''');
      final cover = write(
          app, 'Images/Sony Playstation/Box - Front/Europe/Racer_ Two-01.png');
      write(app, 'Images/Sony Playstation/Box - Front/Europe/Racer_ Two-02.png');
      write(app,
          'Images/Sony Playstation/Box - Front - Reconstructed/Racer_ Two-01.png');
      final snap = write(app,
          'Images/Sony Playstation/Screenshot - Gameplay/Racer_ Two.$id-01.jpg');

      final games = read(
          const LaunchBox(), ['psx/r2 (Disc 1).chd', 'psx/r2 (Disc 2).chd']);
      expect(games, hasLength(2));
      final disc2 = games['psx/r2 (Disc 2).chd']!;
      expect(disc2.title, 'Racer: Two');
      expect(disc2.releaseDate, '1997-03-01');
      expect(disc2.rating, '0.90');
      expect(disc2.images, {'boxart': cover, 'screenshot': snap});
    });

    test('follows a moved picture folder', () {
      write(app, 'Data/Platforms/PSX.xml',
          '<LaunchBox><Game><Title>Racer</Title><ApplicationPath>'
          '${p.join(roms, 'psx', 'Racer.chd')}</ApplicationPath></Game></LaunchBox>');
      write(app, 'Data/Platforms.xml',
          '<LaunchBox><PlatformFolder><MediaType>Box - Front</MediaType>'
          '<FolderPath>..\\covers</FolderPath><Platform>PSX</Platform>'
          '</PlatformFolder></LaunchBox>');
      final cover = write(tmp.path, 'covers/Racer-01.png');
      expect(
          read(const LaunchBox(), ['psx/Racer.chd'])['psx/Racer.chd']!.images,
          {'boxart': cover});
    });
  });

  test('looks only where each app is and leaves out apps with nothing', () {
    write(roms, 'psx/gamelist.xml',
        '<gameList><game><path>./Racer.chd</path></game></gameList>');
    write(app, 'settings/es_settings.xml', '');
    final found = readFrontends(
      RomIndex(roms, [p.join(roms, 'psx', 'Racer.chd')]),
      (f) => [roms, app, p.join(tmp.path, 'missing')],
      problems.add,
    );
    expect(found.map((i) => i.frontendId), ['gamelist']);
    expect(found.single.folders, [roms]);
    expect(found.single.systems, {'psx'});
    expect(problems, isEmpty);
  });
}
