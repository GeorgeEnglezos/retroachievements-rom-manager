import '../strings.dart';

/// Whether achievements can be earned with this exact file. RetroAchievements
/// also lists files it knows but does not accept.
enum RomVersion { supported, wrong, untested, needsPatch }

/// RetroAchievements answers a hash lookup for a file it doesn't accept with
/// the game's id plus one of these, highest first (RAWeb VirtualGameIdService).
const _offsets = {
  RomVersion.needsPatch: 1200000000,
  RomVersion.untested: 1100000000,
  RomVersion.wrong: 1000000000,
};

/// Splits an id from a hash lookup into the game's own id and the version.
(int, RomVersion) splitGameId(int id) {
  for (final MapEntry(key: version, value: offset) in _offsets.entries) {
    if (id > offset) return (id - offset, version);
  }
  return (id, RomVersion.supported);
}

/// The id a hash lookup gives for this version of [gameId], see [splitGameId].
int joinGameId(int gameId, RomVersion version) =>
    gameId + (_offsets[version] ?? 0);

/// The line under a game's name, or null for a supported file. [short] is for a
/// grid tile.
String? romVersionLabel(RomVersion v, {bool short = false}) => switch (v) {
      RomVersion.supported => null,
      RomVersion.wrong =>
        short ? RomVersionStrings.wrongShort : RomVersionStrings.wrong,
      RomVersion.untested =>
        short ? RomVersionStrings.untestedShort : RomVersionStrings.untested,
      RomVersion.needsPatch => RomVersionStrings.needsPatch,
    };
