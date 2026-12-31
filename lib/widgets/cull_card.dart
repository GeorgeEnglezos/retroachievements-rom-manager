import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/folder_stats.dart' show groupedCount;
import '../models/rom_result.dart';
import '../models/scraped_game.dart';
import '../services/cull_deck_builder.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/playlist_store.dart';
import '../services/scraper/scraped_store.dart';
import '../theme/ui_tokens.dart';
import 'game_detail_dialog.dart';
import 'image_viewer.dart';
import 'ra_image.dart';
import 'rom_badges.dart';
import 'rom_thumb.dart';
import 'ui/marquee_text.dart';
import 'ui/ui_button.dart';
import 'ui/ui_card.dart';
import 'ui/ui_progress_bar.dart';
import '../strings.dart';

/// One elimination-game card: art, listing thumbnail, title, file name,
/// achievements and metadata, with the search button supplied by the deck. The
/// console is not repeated here, the deck's header already names it. Tapping
/// any image enlarges it in place; the detail dialog opens from the button
/// beside the search one. Given a wide card (desktop), the cover shares the art
/// area with every other image the game has and an achievement readout.
///
/// Artwork is shown whole (letterboxed on its own panel) rather than cropped to
/// fill: a keep-or-trash call is made off the picture, so cutting the edges off
/// a cover would be hiding the thing being judged.
///
/// Every time a card shows a game it live-fetches that game's full RA detail
/// and redraws with it, so box art and screenshots appear even for games never
/// opened before.
class CullCard extends StatefulWidget {
  final CullCardData card;
  final VoidCallback onSearch;
  // Lets the host deck advance past a ROM deleted from within the dialog.
  final VoidCallback? onDeleted;

  /// Fetches and applies detail onto the rom; true when something changed.
  /// Defaults to [refreshGameDetail] against the app library.
  final Future<bool> Function(RomResult rom)? fetchDetail;

  const CullCard({
    super.key,
    required this.card,
    required this.onSearch,
    this.onDeleted,
    this.fetchDetail,
  });

  /// Below this width the card shows the cover alone over a compact footer.
  static const wideWidth = 700.0;

  @override
  State<CullCard> createState() => _CullCardState();
}

class _CullCardState extends State<CullCard> {
  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void didUpdateWidget(CullCard old) {
    super.didUpdateWidget(old);
    if (old.card.rom != widget.card.rom) _fetch();
  }

  Future<void> _fetch() async {
    final rom = widget.card.rom;
    final fetch = widget.fetchDetail ??
        (r) => refreshGameDetail(r, library: Library.instance);
    if (await fetch(rom) && mounted && widget.card.rom == rom) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) => _CullCardView(
        card: widget.card,
        onSearch: widget.onSearch,
        onDeleted: widget.onDeleted,
      );
}

class _CullCardView extends StatelessWidget {
  final CullCardData card;
  final VoidCallback onSearch;
  final VoidCallback? onDeleted;

  const _CullCardView({
    required this.card,
    required this.onSearch,
    this.onDeleted,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final rom = card.rom;
    // One lookup, shared by the art fallback and the meta line gap-fill below.
    final scraped = ScrapedStore.instance.get(rom.filePath);
    return UiCard(
      padding: EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= CullCard.wideWidth
            ? _wide(context, ui, rom, scraped)
            : _compact(context, ui, rom, scraped),
      ),
    );
  }

  // Desktop: the art row (cover, other shots, achievement readout) over a
  // 104px footer with the title, file name, meta line and the two buttons.
  Widget _wide(
      BuildContext context, UiTokens ui, RomResult rom, ScrapedGame? scraped) {
    final metaLine = _metaLine(rom, scraped);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: _gallery(ui, rom, scraped),
          ),
        ),
        Container(
          height: 104,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: ui.hairline)),
          ),
          child: Row(
            children: [
              RomThumb(rom: rom, size: 56, raArt: rom.imageIcon),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Title first, the badges riding after it: a long name takes
                    // them to a second line instead of cutting them off.
                    Text.rich(
                      TextSpan(children: [
                        // The space and right-side padding keep a wrapped
                        // row of badges flush with the title.
                        TextSpan(text: card.title),
                        const TextSpan(text: ' '),
                        for (final b in _badges(rom, ui))
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: b),
                          ),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ui.body.copyWith(
                          fontSize: 18,
                          height: 24 / 18,
                          fontWeight: FontWeight.w600),
                    ),
                    // An unmatched ROM titles itself from its file name, so
                    // only show the line when it says something new.
                    if (rom.fileName != card.title) ...[
                      const SizedBox(height: 2),
                      Text(rom.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 13, height: 18 / 13, color: ui.muted)),
                    ],
                    if (metaLine.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(metaLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                              fontSize: 13, height: 18 / 13, color: ui.muted)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              UiButton(
                label: CullStrings.searchGoogle,
                icon: Icons.search,
                variant: UiButtonVariant.secondary,
                onPressed: onSearch,
              ),
              const SizedBox(width: 16),
              UiButton(
                label: CullStrings.gameDetails,
                icon: Icons.info_outline,
                variant: UiButtonVariant.secondary,
                onPressed: () => _openDetails(context, rom, scraped),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Phones: the cover (or the game's icon) over the achievement count, the
  // title block and the two buttons. On a phone held sideways the cover stands
  // beside them.
  Widget _compact(
      BuildContext context, UiTokens ui, RomResult rom, ScrapedGame? scraped) {
    final metaLine = _metaLine(rom, scraped);
    final total = rom.achievementCount ?? 0;
    final earned = rom.earnedAchievements ?? 0;
    final badges = _badges(rom, ui);
    final small =
        ui.body.copyWith(fontSize: 13, height: 18 / 13, color: ui.muted);
    final info = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (total > 0) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(CullStrings.achievementsLabel,
                      style: ui.body.copyWith(
                          fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                Text.rich(
                  TextSpan(
                    text: '$earned',
                    children: [
                      TextSpan(
                        text: '/$total',
                        style: TextStyle(
                            color: ui.muted, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                  style: ui.mono.copyWith(
                      fontSize: 22,
                      height: 26 / 22,
                      fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 6),
            UiProgressBar.count(earned: earned, total: total, height: 12),
            const SizedBox(height: 14),
            Container(height: 1, color: ui.hairline),
            const SizedBox(height: 14),
          ],
          MarqueeText(card.title,
              style: ui.body.copyWith(
                  fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          // One line however many badges there are: they slide in their part
          // of it, so they can't starve the art above.
          if (badges.isNotEmpty || rom.fileName != card.title)
            LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth: rom.fileName == card.title
                            ? c.maxWidth
                            : c.maxWidth * 0.6),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final b in badges)
                            Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: b),
                        ],
                      ),
                    ),
                  ),
                  if (rom.fileName != card.title)
                    Expanded(
                      child: Text(rom.fileName,
                          style: small,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            ),
          if (metaLine.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(metaLine,
                  style: small, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: UiButton(
                  padding: 8,
                  label: CullStrings.searchGoogle,
                  icon: Icons.search,
                  variant: UiButtonVariant.secondary,
                  onPressed: onSearch,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: UiButton(
                  padding: 8,
                  label: HomeStrings.details,
                  icon: Icons.info_outline,
                  variant: UiButtonVariant.secondary,
                  onPressed: () => _openDetails(context, rom, scraped),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    // No cover: the game's icon stands in for it.
    final art = scraped?.chosenCover != null ||
            rom.boxArt != null ||
            scraped?.thumbPath != null ||
            rom.thumbArt == null
        ? _buildArt(ui, rom, scraped)
        : ColoredBox(
            color: ui.surfaceAlt,
            child: LayoutBuilder(
              builder: (context, c) => Center(
                child: RomThumb(
                  rom: rom,
                  size: (c.biggest.shortestSide - 16).clamp(0.0, 168.0),
                  raArt: rom.thumbArt,
                ),
              ),
            ),
          );
    if (context.isLandscapePhone) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: art),
          Expanded(flex: 2, child: SingleChildScrollView(child: info)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [Expanded(child: art), info],
    );
  }

  void _openDetails(
          BuildContext context, RomResult rom, ScrapedGame? scraped) =>
      showDialog(
        context: context,
        builder: (_) => GameDetailDialog(
          rom: rom,
          store: PlaylistStore(),
          discs: card.discs.length > 1 ? card.discs : null,
          scraped: scraped,
          onDeleted: onDeleted,
        ),
      );

  List<Widget> _badges(RomResult rom, UiTokens ui) => [
        ?achBadge(rom, ui),
        ?noAchBadge(rom),
        ?hotBadge(rom),
        ?discBadge(card.discs.length, ui, path: card.rom.filePath),
        ...tagBadges(rom.fileName),
      ];

  // The user's pick, then RA box art; else imported (Skraper) box art on
  // disk; else a placeholder icon. Same lookup/fallback chain as RomThumb.
  Widget _buildArt(UiTokens ui, RomResult rom, ScrapedGame? scraped) {
    if (scraped?.chosenCover == null && rom.boxArt != null) {
      return _panel(
        ui,
        RaImage(
          url: raImageUrl(rom.boxArt!),
          fit: BoxFit.contain,
          zoomable: true,
          error: _placeholder(ui),
          placeholder: const Center(
              child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    final scrapedArt = scraped?.thumbPath;
    if (scrapedArt != null) {
      return _localImage(
        ui,
        scrapedArt,
        // Decode at a bounded width instead of native resolution: scraper
        // PNGs are full covers and this card is never wider than that on any
        // supported platform, so a full-res decode would just waste memory.
        cacheWidth: 600,
      );
    }
    return _placeholder(ui);
  }

  // The ground a whole-image render sits on, so the letterbox bands around a
  // portrait cover read as part of the card instead of a gap.
  Widget _panel(UiTokens ui, Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          color: ui.surfaceAlt,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(padding: const EdgeInsets.all(6), child: child),
      );

  // Imported (Skraper) media from disk, tap-to-zoom like [RaImage] does for RA
  // art. The viewer gets the undecoded file so zooming isn't capped at the
  // thumbnail's decode width.
  Widget _localImage(UiTokens ui, String path,
          {required int cacheWidth, double errorIcon = 64}) =>
      Builder(
        builder: (context) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showImageViewer(context, FileImage(File(path))),
          child: _panel(
            ui,
            Image.file(
              File(path),
              fit: BoxFit.contain,
              cacheWidth: cacheWidth,
              errorBuilder: (_, _, _) => _placeholder(ui, icon: errorIcon),
            ),
          ),
        ),
      );

  Widget _placeholder(UiTokens ui, {double icon = 64}) => DecoratedBox(
        decoration: BoxDecoration(
          color: ui.surfaceAlt,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Center(
          child:
              Icon(Icons.videogame_asset_outlined, size: icon, color: ui.muted),
        ),
      );

  // The art row: the square cover, a column with every other image the game
  // has, and the achievement readout the keep-or-trash call turns on. Falls
  // back to the plain cover when the game has neither.
  Widget _gallery(UiTokens ui, RomResult rom, ScrapedGame? scraped) {
    final extras = _extraImages(rom, scraped);
    final panel = _achievements(ui, rom);
    if (extras.isEmpty && panel == null) return _buildArt(ui, rom, scraped);
    return LayoutBuilder(builder: (context, c) {
      // Square cover as tall as the row; the shots column keeps the drawn
      // 213:400 proportion beside it.
      final side = c.maxHeight.clamp(0.0, c.maxWidth * 0.45);
      return Row(
        // No set to report on: the pictures sit centred instead of leaving
        // the readout's half of the card empty.
        mainAxisAlignment: panel == null
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: side, child: _buildArt(ui, rom, scraped)),
          if (extras.isNotEmpty) ...[
            const SizedBox(width: 16),
            SizedBox(
              width: side * 213 / 400,
              child: extras.length <= 2
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < extras.length; i++) ...[
                          if (i > 0) const SizedBox(height: 16),
                          Expanded(child: _shot(ui, extras[i])),
                        ],
                      ],
                    )
                  : GridView.count(
                      crossAxisCount: 2,
                      padding: EdgeInsets.zero,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 6,
                      childAspectRatio: 4 / 3,
                      children: [for (final e in extras) _shot(ui, e)],
                    ),
            ),
          ],
          if (panel != null) ...[
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 8, top: 4),
                child: panel,
              ),
            ),
          ],
        ],
      );
    });
  }

  // Set size and how far in the user already is, the award, what is left to
  // master, then the set's figures at the bottom. Scrolls on a short window
  // rather than overflowing. Null when the game has no set to report on.
  Widget? _achievements(UiTokens ui, RomResult rom) {
    final total = rom.achievementCount ?? 0;
    if (total == 0) return null;
    final earned = rom.earnedAchievements ?? 0;
    final award = raAwardLabel(rom.highestAward);
    final strong = ui.body.copyWith(fontWeight: FontWeight.w600);
    final facts = [
      if ((rom.points ?? 0) > 0)
        (GameStrings.points, groupedCount(rom.points!)),
      if ((rom.numPlayersCasual ?? 0) > 0)
        (GameStrings.players, groupedCount(rom.numPlayersCasual!)),
      if (rom.lastPlayed != null)
        (SortStrings.lastPlayed, GameStrings.shortDate(rom.lastPlayed!)),
      if (rom.setUpdated != null)
        (GameStrings.setUpdated, GameStrings.shortDate(rom.setUpdated!)),
    ];
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(CullStrings.achievementsLabel,
                    style: ui.body.copyWith(
                        fontSize: 16,
                        height: 22 / 16,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 12),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$earned'),
                    TextSpan(
                      text: '/$total',
                      style: TextStyle(
                          color: ui.muted, fontWeight: FontWeight.w500),
                    ),
                  ]),
                  style: ui.mono.copyWith(
                      fontSize: 34,
                      height: 38 / 34,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.68),
                ),
                const SizedBox(height: 10),
                UiProgressBar.count(
                  earned: earned,
                  total: total,
                  height: 14,
                  color: ui.progress,
                ),
                if (award != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(Icons.emoji_events,
                          size: 16, color: ui.accent),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(award,
                            style:
                                strong.copyWith(color: ui.accent)),
                      ),
                    ],
                  ),
                ],
                if (earned < total) ...[
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: CullStrings.toGo(total - earned),
                          style: strong.copyWith(color: ui.text)),
                      const TextSpan(text: GameStrings.forMastery),
                    ]),
                    style: ui.body.copyWith(color: ui.muted),
                  ),
                ],
                const Spacer(),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Container(height: 1, color: ui.hairline),
                  const SizedBox(height: 14),
                  for (final (label, value) in facts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 105,
                            child: Text(label,
                                style: ui.body.copyWith(color: ui.muted)),
                          ),
                          const SizedBox(width: 16),
                          Expanded(child: Text(value, style: strong)),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Every image besides the hero cover: RA's title-screen and in-game shots,
  // then imported (Skraper) media, minus video and minus the file the hero is
  // already showing. The RA icon is left out, it has its own slot beside the
  // title. Records are (path, isLocalFile).
  List<(String, bool)> _extraImages(RomResult rom, ScrapedGame? scraped) {
    final heroLocal =
        scraped?.chosenCover ?? (rom.boxArt == null ? scraped?.thumbPath : null);
    final keys = scraped == null
        ? const <String>[]
        : (scraped.images.keys.where((k) => k != 'video').toList()..sort());
    return [
      if (rom.imageTitle != null) (rom.imageTitle!, false),
      if (rom.imageIngame != null) (rom.imageIngame!, false),
      for (final k in keys)
        if (scraped!.images[k] != heroLocal) (scraped.images[k]!, true),
    ];
  }

  Widget _shot(UiTokens ui, (String, bool) shot) {
    final (path, isLocal) = shot;
    if (!isLocal) {
      return _panel(
        ui,
        RaImage(
          url: raImageUrl(path),
          fit: BoxFit.contain,
          zoomable: true,
          error: _placeholder(ui, icon: 24),
        ),
      );
    }
    return _localImage(ui, path, cacheWidth: 400, errorIcon: 24);
  }

  // "Genre, 1997, Publisher, 350 points, 1,200 players, 12.3 MB", filling RA
  // gaps from imported metadata and skipping missing parts.
  String _metaLine(RomResult rom, ScrapedGame? scraped) => [
        raOrScraped(rom.genre, scraped?.genre),
        raOrScraped(rom.released, scraped?.releaseDate),
        raOrScraped(rom.publisher, scraped?.publisher) ??
            raOrScraped(rom.developer, scraped?.developer),
        if ((rom.points ?? 0) > 0) GameStrings.pointsLong(rom.points!),
        if ((rom.numPlayersCasual ?? 0) > 0)
          CullStrings.players(groupedCount(rom.numPlayersCasual!)),
        rom.fileSizeLabel,
      ].whereType<String>().join(CommonStrings.listSep);
}
