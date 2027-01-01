import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../pref_keys.dart';
import 'artwork_site.dart';
import 'screenscraper.dart';

/// The site to ask for a kind of artwork, and whether it is the [only] one or
/// just the first.
typedef SitePick = ({String site, bool only});

/// What the user wants downloaded, and from where. Remembered between runs.
class ArtChoices {
  final Set<ArtKind> kinds;
  final Map<ArtKind, SitePick> _picks;

  /// The one site to take everything from this time, whatever was picked. Not
  /// remembered.
  final String? from;

  const ArtChoices({
    this.kinds = const {ArtKind.covers, ArtKind.details},
    this._picks = const {},
    this.from,
  });

  SitePick pick(ArtKind kind) =>
      _picks[kind] ?? (site: ScreenScraper.siteId, only: false);

  /// [sites] in the order to ask them for [kind]. A picked site that isn't
  /// among them, because the user signed out, leaves it to the others. Those
  /// that never have [kind] are left out.
  List<ArtworkSite> order(ArtKind kind, List<ArtworkSite> sites) {
    sites = [
      for (final s in sites)
        if (s.offers(kind) && (from == null || s.id == from)) s,
    ];
    final (:site, :only) = pick(kind);
    final picked = sites.where((s) => s.id == site).toList();
    if (picked.isEmpty) return sites;
    return only ? picked : [...picked, ...sites.where((s) => s.id != site)];
  }

  ArtChoices tick(ArtKind kind, bool on) => ArtChoices(
        kinds: on ? {...kinds, kind} : ({...kinds}..remove(kind)),
        picks: _picks,
        from: from,
      );

  ArtChoices withPick(ArtKind kind, SitePick pick) =>
      ArtChoices(kinds: kinds, picks: {..._picks, kind: pick}, from: from);

  ArtChoices onlyFrom(String? site) =>
      ArtChoices(kinds: kinds, picks: _picks, from: site);

  static Future<ArtChoices> load() async {
    final raw = (await SharedPreferences.getInstance())
        .getString(PrefKeys.artworkChoices);
    if (raw == null) return const ArtChoices();
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final names = ArtKind.values.asNameMap();
      return ArtChoices(
        kinds: {for (final k in json['kinds'] as List) ?names[k]},
        picks: {
          for (final e in (json['sites'] as Map<String, dynamic>).entries)
            ?names[e.key]: (
              site: (e.value as Map)['site'] as String,
              only: (e.value as Map)['only'] as bool,
            ),
        },
      );
    } catch (_) {
      return const ArtChoices();
    }
  }

  Future<void> save() async {
    await (await SharedPreferences.getInstance()).setString(
      PrefKeys.artworkChoices,
      jsonEncode({
        'kinds': [for (final k in kinds) k.name],
        'sites': {
          for (final e in _picks.entries)
            e.key.name: {'site': e.value.site, 'only': e.value.only},
        },
      }),
    );
  }
}
