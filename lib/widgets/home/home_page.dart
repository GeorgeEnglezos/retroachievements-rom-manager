import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/folder_stats.dart' show groupedCount;
import '../../services/game_art.dart';
import '../../services/home_content.dart';
import '../../services/home_grid.dart';
import '../../services/home_layout.dart';
import '../../services/scraper/scraped_store.dart';
import '../../strings.dart';
import '../../theme/ui_tokens.dart';
import '../page_header.dart';
import '../phone_header.dart';
import '../rom_thumb.dart';
import '../ui/ui_button.dart';
import '../ui/ui_section_title.dart';
import 'home_section.dart';

/// Home's side padding, and on a phone the space between its sections.
double homeSide(BuildContext context) => context.hasSideMenuLayout ? 29 : 16;
const double homeGap = 24;

/// Home's grid in pixels: [homeColumns] columns across the width it is given
/// and rows that grow with the text, with a gap between sections.
class HomeGridMetrics {
  /// From one column, or row, to the next.
  final double pitch, row;

  HomeGridMetrics(BuildContext context, double width)
      : pitch = (width + gap) / homeColumns,
        row = MediaQuery.textScalerOf(context).scale(20);

  static const double gap = 16;

  Rect rectOf(HomeRect r) => Rect.fromLTWH(
      r.x * pitch, r.y * row, r.w * pitch - gap, r.h * row - gap);

  /// How tall [rows] are together.
  double heightOf(int rows) => math.max(0, rows * row - gap);
}

/// A section as it stands on the grid: its title, then its content filling
/// the rest.
class HomeGridSection extends StatelessWidget {
  final Widget? title;
  final Widget body;
  const HomeGridSection({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[title!, const SizedBox(height: 10)],
          Expanded(child: body),
        ],
      );
}

/// A Home the user made: its header, then its sections. A wide window puts
/// each where the user placed it on the grid; a phone shows them one under
/// the other in the order of the list. Sections with nothing to show are left
/// out, and so are the rows only they took up.
class HomePage extends StatelessWidget {
  final HomeLayout layout;
  final HomeContent content;
  final HomeActions actions;

  /// Null leaves the Edit Home button out (Kiosk mode, previews).
  final VoidCallback? onEdit;

  const HomePage({
    super.key,
    required this.layout,
    required this.content,
    required this.actions,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final wide = context.hasSideMenuLayout;
    final side = homeSide(context);
    final hidden = {
      for (final s in layout.sections)
        if (content.isEmpty(s, layout)) s.id,
    };
    final rects = closeGaps(layout.rects, hidden);
    final order = idsByPlace(rects);
    final shown = [
      for (final s in layout.sections)
        if (!hidden.contains(s.id)) s,
    ];
    final plain = layout.header.style == HomeHeaderStyle.plain;
    // Without a header the button goes into the large picture at the top, or
    // on a line of its own. Either way it stands at the top right, so not in a
    // picture with something beside it.
    final bare = layout.header.style == HomeHeaderStyle.none;
    final first = wide
        ? shown.where((s) => s.id == order.firstOrNull).firstOrNull
        : shown.firstOrNull;
    final inPicture = bare &&
        first != null &&
        first.large &&
        (!wide || rects[first.id]!.x + rects[first.id]!.w == homeColumns);
    final edit = onEdit == null ? null : EditHomeButton(onPressed: onEdit!);

    Widget body(HomeSection s) => HomeSectionBody(
          section: s,
          content: content,
          layout: layout,
          actions: actions,
          corner: inPicture && s.id == first.id ? edit : null,
        );

    // A phone's rows slide out to the screen's edge, so the padding is theirs
    // to add.
    Widget stacked(HomeSection s) {
      final pad = EdgeInsets.symmetric(horizontal: side);
      return Column(
        key: ValueKey(s.id),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (homeShowsTitle(s)) ...[
            Padding(
                padding: pad, child: UiSectionTitle(homeTitle(s, content))),
            const SizedBox(height: 10),
          ],
          Padding(padding: _slides(s) ? EdgeInsets.zero : pad, child: body(s)),
        ],
      );
    }

    final page = SingleChildScrollView(
      primary: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (layout.header.style == HomeHeaderStyle.picture)
            HomeBanner(header: layout.header, content: content, action: edit),
          Padding(
            padding: EdgeInsets.fromLTRB(
                wide ? side : 0, wide ? 20 : 16, wide ? side : 0, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (bare && !inPicture && edit != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        0, 0, wide ? 0 : side, homeGap / 2),
                    child: Align(alignment: Alignment.centerRight, child: edit),
                  ),
                if (shown.isEmpty)
                  const _Nothing()
                else if (wide)
                  LayoutBuilder(
                    builder: (context, c) {
                      final grid = HomeGridMetrics(context, c.maxWidth);
                      return SizedBox(
                        height: grid.heightOf(bottomOf(rects.values)),
                        child: Stack(
                          children: [
                            for (final s in shown)
                              Positioned.fromRect(
                                key: ValueKey(s.id),
                                rect: grid.rectOf(rects[s.id]!),
                                child: HomeGridSection(
                                  title: homeShowsTitle(s)
                                      ? UiSectionTitle(homeTitle(s, content))
                                      : null,
                                  body: body(s),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  )
                else
                  for (final (i, s) in shown.indexed) ...[
                    if (i > 0) const SizedBox(height: homeGap),
                    stacked(s),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
    if (!plain) {
      return SafeArea(bottom: false, child: page);
    }
    final title = layout.header.title ?? HomeStrings.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        wide
            ? PageHeader(
                title: title,
                subtitle: headerLine(layout.header, content),
                actions: [?edit],
              )
            : PhoneHeader(
                title: title,
                actions: [if (onEdit != null) EditHomeIcon(onPressed: onEdit!)],
              ),
        Expanded(child: page),
      ],
    );
  }

  static bool _slides(HomeSection s) =>
      s.kind == HomeKind.systems ||
      const {HomeDesign.covers, HomeDesign.namedCovers, HomeDesign.icons}
          .contains(s.design);
}

String headerLine(HomeHeader header, HomeContent content) {
  final stats = content.dashboard.stats;
  return switch (header.line) {
    HomeHeaderLine.library =>
      HomeEditStrings.library(groupedCount(stats.totalGames), stats.systems),
    HomeHeaderLine.mastered => HomeEditStrings.mastered(stats.mastered),
  };
}

/// The picture across the top with Home's title on it.
class HomeBanner extends StatelessWidget {
  final HomeHeader header;
  final HomeContent content;
  final Widget? action;

  const HomeBanner(
      {super.key, required this.header, required this.content, this.action});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final wide = context.hasSideMenuLayout;
    final side = homeSide(context);
    final rom = content.gameOf(header.game);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          header.title ?? HomeStrings.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ui.display.copyWith(
              fontSize: wide ? 34 : 28, height: 40 / 34, color: kOnScrim),
        ),
        Text(
          headerLine(header, content),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ui.body.copyWith(height: 20 / 14, color: kOnScrim),
        ),
      ],
    );
    return Container(
      height: wide ? 128 : 150,
      color: kScrim,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (rom != null)
            ListenableBuilder(
              listenable: gamePictureChanges,
              builder: (_, _) => ArtImage(
                sources: wideArt(rom, ScrapedStore.instance.get(rom.filePath),
                    gameArtListenable.value),
                size: null,
                decodeWidth: 1600,
                fitOf: (_) => BoxFit.cover,
                fallback: const SizedBox.shrink(),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  kScrim,
                  kScrim.withValues(alpha: 0.85),
                  kScrim.withValues(alpha: 0.25),
                  kScrim.withValues(alpha: 0.1),
                ],
                stops: const [0, 0.3, 0.7, 1],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 16),
            child: wide
                ? Row(
                    children: [
                      Expanded(child: words),
                      const SizedBox(width: 16),
                      ?action,
                    ],
                  )
                : Stack(
                    children: [
                      Align(alignment: Alignment.bottomLeft, child: words),
                      if (action case final action?)
                        Align(alignment: Alignment.topRight, child: action),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class EditHomeButton extends StatelessWidget {
  final VoidCallback onPressed;
  const EditHomeButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => UiButton(
        label: HomeEditStrings.edit,
        icon: Icons.edit_outlined,
        variant: UiButtonVariant.secondary,
        height: 36,
        onPressed: onPressed,
      );
}

/// Edit Home in a phone's header.
class EditHomeIcon extends StatelessWidget {
  final VoidCallback onPressed;
  const EditHomeIcon({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => PhoneIconButton(
        icon: Icons.edit_outlined,
        size: 20,
        tooltip: HomeEditStrings.edit,
        onPressed: onPressed,
      );
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 72, 16, 0),
      child: Column(
        children: [
          Text(HomeEditStrings.nothing,
              textAlign: TextAlign.center,
              style: ui.display.copyWith(fontSize: 20)),
          const SizedBox(height: 8),
          Text(HomeEditStrings.nothingBody,
              textAlign: TextAlign.center,
              style: ui.body.copyWith(color: ui.muted)),
        ],
      ),
    );
  }
}
