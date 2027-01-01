import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:rarm/services/app_mode.dart';
import 'package:rarm/services/display_name.dart';
import 'package:rarm/services/play_view.dart';
import 'package:rarm/services/rom_tap.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appModeListenable.value = AppMode.cleaning;
    playViewListenable.value = const PlayView();
    cleaningViewListenable.value = PlayView.all;
  });

  test('round-trips through JSON', () {
    const v = PlayView(
      achievementCount: false,
      hot: false,
      noAchievements: true,
      fileTags: true,
      folderDetails: true,
      layout: PlayLayout.grid,
    );
    expect(PlayView.fromJson(v.toJson()).toJson(), v.toJson());
  });

  test('fromJson falls back to the defaults for missing keys', () {
    // A setting added after the user last saved must read as its default, not
    // as off, so an upgrade doesn't silently blank someone's listings.
    expect(PlayView.fromJson(const {}).toJson(), const PlayView().toJson());
  });

  test('copyWith changes only the named field', () {
    const base = PlayView();
    expect(base.copyWith(hot: false).hot, isFalse);
    expect(base.copyWith(hot: false).achievementCount,
        base.achievementCount);
    expect(base.copyWith(fileTags: true).fileTags, isTrue);
    expect(base.copyWith(fileTags: true).hot, base.hot);
    expect(base.copyWith(layout: PlayLayout.grid).layout, PlayLayout.grid);
    expect(base.copyWith(layout: PlayLayout.grid).hot, base.hot);
  });

  test('save then load survives a restart', () async {
    await savePlayView(const PlayView(hot: false, layout: PlayLayout.list));
    playViewListenable.value = const PlayView();
    await initPlayView();
    expect(playViewListenable.value.hot, isFalse);
    expect(playViewListenable.value.layout, PlayLayout.list);
  });

  test('an upgrade keeps the shared choices in both modes', () async {
    SharedPreferences.setMockInitialValues({
      'name_display_mode': 'folderName',
      'home_combine_systems': true,
      'rom_tap_action': 'play',
      'play_view': '{"hot":false}',
    });
    await nameModeListenable.init();
    await initCombineSystems();
    await romTapListenable.init();
    await initPlayView();
    for (final v in [playViewListenable.value, cleaningViewListenable.value]) {
      expect((v.fullNames, v.combineSystems, v.tap),
          (false, true, RomTapAction.play));
    }
    expect(playViewListenable.value.hot, isFalse);
  });

  test('each mode keeps its own click and names', () async {
    await initPlayView();
    await savePlayView(
        const PlayView(tap: RomTapAction.play, fullNames: false));
    await savePlayView(PlayView.all.copyWith(cull: false), AppMode.cleaning);
    expect(romTapListenable.value, RomTapAction.detail);
    expect(playView.cull, isFalse);

    appModeListenable.value = AppMode.gaming;
    expect(romTapListenable.value, RomTapAction.play);
    expect(nameModeListenable.value, NameMode.folderName);

    cleaningViewListenable.value = PlayView.all;
    await initPlayView();
    expect(cleaningViewListenable.value.cull, isFalse);
  });

  test('a corrupt stored value leaves the defaults in place', () async {
    SharedPreferences.setMockInitialValues({'play_view': 'not json'});
    await initPlayView();
    expect(playViewListenable.value.toJson(), const PlayView().toJson());
  });

  test('sizes hide in Kiosk only', () {
    expect(shownSize(3 << 30), '3.0 GB');
    appModeListenable.value = AppMode.gaming;
    expect(shownSize(3 << 30), isNull);
    playViewListenable.value = const PlayView(folderDetails: true);
    expect(shownSize(3 << 30), '3.0 GB');
  });

  test('cleaning mode ignores the play settings', () {
    playViewListenable.value =
        const PlayView(hot: false, fileTags: false);
    expect(playView.hot, isTrue);
    expect(playView.fileTags, isTrue);

    appModeListenable.value = AppMode.gaming;
    expect(playView.hot, isFalse);
    expect(playView.fileTags, isFalse);
  });

  test('a placeholder RA title falls back to the cleaned file name', () {
    appModeListenable.value = AppMode.gaming;
    expect(listingTitle('GAME #1100002368', 'block_stacker.sfc'),
        'block stacker');
  });

  test('kiosk falls back to a cleaned file name when there is no RA title',
      () {
    const file = 'Block Stacker (Europe) (Rev 1) [!].sfc';
    expect(listingTitle(null, file), file); // cleaning keeps the raw name

    appModeListenable.value = AppMode.gaming;
    expect(listingTitle(null, file), 'Block Stacker');
    expect(listingTitle('Cave Hopper', file), 'Cave Hopper');
    // Nothing left after cleaning: the raw name beats a blank title.
    expect(listingTitle(null, '(Beta).sfc'), '(Beta).sfc');
  });

  test('a Switch file drops its bracketed id and tags in both modes', () {
    const file = 'Sample Game [0100AAA0BBBC4000][v0][Base].nsp';
    expect(listingTitle(null, file), 'Sample Game');
    appModeListenable.value = AppMode.gaming;
    expect(listingTitle(null, file), 'Sample Game');
    // Only brackets in the name: the raw name beats a blank title.
    expect(listingTitle(null, '[0100AAA0BBBC4000].nsp'),
        '[0100AAA0BBBC4000].nsp');
  });

  test('a 3DS row drops what dumpers add, but an update says so', () {
    expect(listingTitle(null, 'Sample Game (EUR) Decrypted.cci'), 'Sample Game');
    expect(listingTitle(null, 'Sample Game Update.cia'),
        'Sample Game Update.cia');
  });
}
