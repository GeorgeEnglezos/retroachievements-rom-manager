import '../models/rom_version.dart';

/// Computes the playlist membership key for a game/file. Matched games are keyed
/// by RA game id so all copies/regions collapse to one entry and survive
/// renames; unmatched files fall back to their path. A version RA doesn't
/// accept keeps a key of its own, so trashing it never takes the good copy
/// along.
String memberKeyFor({
  required int? gameId,
  required String filePath,
  RomVersion version = RomVersion.supported,
}) =>
    gameId != null
        ? 'ra:${joinGameId(gameId, version)}'
        : 'path:$filePath';
