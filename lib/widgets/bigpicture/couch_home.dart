import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../models/rom_result.dart';
import '../../services/play_view.dart';
import '../../services/home_dashboard.dart';
import '../../services/playlist_store.dart';
import '../../theme/ui_tokens.dart';
import '../unlock_history.dart';
import 'couch_hero.dart';
import 'couch_shelves.dart' show CouchEmpty;
import 'home_shelf.dart';
import '../../strings.dart';

/// Home: the two featured games (closest to beat + closest to mastery) across
/// the top, then the "jump back in / closest to mastery / popular and
/// unplayed" rows with the recent unlocks beside them. The desktop layout fits
/// whole tiles to the width; phones and narrow windows get a vertically
/// scrolling stack with sideways-scrolling rows. Stateless; the screen owns the
/// data load and the actions.
class CouchHome extends StatelessWidget {
  final HomeDashboard dashboard;
  final PlaylistStore store;
  // A plain click on a game (details or launch, per the tap setting).
  final void Function(RomResult rom) onOpen;
  final void Function(RomResult rom) onPlay;
  final void Function(RomResult rom) onDetails;
  // Dismiss a featured game so the next candidate takes its place there.
  final void Function(RomResult rom) onIgnore;

  /// The Jump back in row where it is more than the dashboard's: with the
  /// games started from the app.
  final List<RomResult>? jumpBackIn;

  const CouchHome({
    super.key,
    required this.dashboard,
    this.jumpBackIn,
    required this.store,
    required this.onOpen,
    required this.onPlay,
    required this.onDetails,
    required this.onIgnore,
  });

  // Desktop geometry from the board: 20/29 page padding, 24 between areas, a
  // 288 unlocks column.
  static const _pad = EdgeInsets.fromLTRB(29, 20, 29, 20);
  static const double _gap = 24;
  static const double _unlocksWidth = 288;

  // The lower area never gets shorter than this; below it the page scrolls.
  static const double _minLowerHeight = 300;

  // Section title + gap + the card (18 padding around 164 of content, plus
  // its 1px border).
  static const double _heroBlockHeight = 24 + 10 + 18 * 2 + 164 + 2;

  @override
  Widget build(BuildContext context) {
    if (!dashboard.hasContent) {
      return const CouchEmpty(message: HomeStrings.libraryEmpty);
    }
    return context.hasSideMenuLayout
        ? _desktop()
        : _compact(phone: MediaQuery.sizeOf(context).width < kBreakCompact);
  }

  Widget _desktop() {
    final heroes = _heroes();
    final rows = _rows();
    return LayoutBuilder(
      builder: (context, c) {
        final heroSpace = heroes == null ? 0.0 : _heroBlockHeight + _gap;
        final lower = math.max(
            c.maxHeight - _pad.vertical - heroSpace, _minLowerHeight);
        return SingleChildScrollView(
          padding: _pad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (heroes != null) ...[heroes, const SizedBox(height: _gap)],
              SizedBox(
                height: lower,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, r) in rows.indexed) ...[
                              if (i > 0) const SizedBox(height: 18),
                              HomeShelf(
                                title: r.title,
                                games: r.games,
                                store: store,
                                onOpen: onOpen,
                                shortestRow: rows
                                    .map((r) => r.games.length)
                                    .reduce(math.min),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: _gap),
                    const SizedBox(
                      width: _unlocksWidth,
                      child: UnlockHistory(fillHeight: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The phone/narrow layout: the library totals, the featured games side by
  /// side (stacked on a phone-width screen), rows that slide sideways, the
  /// unlocks below. The whole thing scrolls vertically.
  Widget _compact({required bool phone}) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 12, bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Builder(
              builder: (context) => Text(
                HomeStrings.phoneSummary(
                  games: groupedCount(dashboard.stats.totalGames),
                  systems: dashboard.stats.systems,
                  size: shownSize(dashboard.stats.totalSizeBytes),
                ),
                style: context.ui.body.copyWith(
                    fontSize: 13, height: 18 / 13, color: context.ui.muted),
              ),
            ),
          ),
          if (_heroes(stacked: phone) case final heroes?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: heroes,
            ),
          for (final r in _rows())
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: HomeShelf(
                title: r.title,
                games: r.games,
                store: store,
                onOpen: onOpen,
                scrolls: true,
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 22, 16, 0),
            child: UnlockHistory(),
          ),
        ],
      ),
    );
  }

  /// The non-empty rows, in display order. Empty buckets are dropped so a
  /// sparse library doesn't leave labelled blanks.
  List<({String title, List<RomResult> games})> _rows() => [
        (
          title: HomeStrings.rowJumpBackIn,
          games: jumpBackIn ?? dashboard.continuePlaying
        ),
        (
          title: HomeStrings.rowClosestToMastery,
          games: dashboard.closestToMastery
        ),
        (
          title: HomeStrings.rowPopularUnplayed,
          games: dashboard.popularUnplayed
        ),
      ].where((r) => r.games.isNotEmpty).toList();

  /// The two featured games: closest to beat left, mastery right. A library
  /// with no beat target shows the mastery one alone; none at all, null.
  Widget? _heroes({bool stacked = false}) {
    final spotlight = dashboard.spotlight;
    if (spotlight == null) return null;
    final beat = dashboard.beatSpotlight;
    CouchHero hero(RomResult rom, String title) => CouchHero(
          rom: rom,
          title: title,
          onPlay: () => onPlay(rom),
          onDetails: () => onDetails(rom),
          onIgnore: () => onIgnore(rom),
        );
    final mastery = hero(spotlight, HomeStrings.mastery);
    if (beat == null) return mastery;
    final beatHero = hero(beat, HomeStrings.closestToBeat);
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [beatHero, const SizedBox(height: 20), mastery],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: beatHero),
        const SizedBox(width: _gap),
        Expanded(child: mastery),
      ],
    );
  }
}
